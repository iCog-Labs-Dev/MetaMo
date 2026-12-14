"""Parsing and validation of trusted host configuration for inspection, send and write bindings.

Pure functions: installation and startup state live in host_provisioning.py.
The host owns this file and the configured filesystem paths throughout the session.
Only command-count costs are modeled here; Core's host hooks reserve and settle them.
"""
import json
import ipaddress
from pathlib import Path
import re
import stat

from host_files import writable_root
from host_records import (MAX_SEND_TEXT_CHARS, ConfigError, Symbol, encode, identifier,
                          identifiers, items, keys, quantity, record, unique_object,
                          validate_send_text)


# Skills whose one argument is the writable root rather than an exact command.
ROOT_SKILLS = ("write-file", "append-file")


def constraint(value):
    if not isinstance(value, list) or not value:
        raise ConfigError("invalid constraint")
    name = value[0]
    if name in ("DenySkill", "RequirePermission", "DenyEgress") and len(value) == 2:
        return record(name, identifier(value[1]))
    if name == "MaxCost" and len(value) == 4:
        return record(name, identifier(value[1]), identifier(value[2]), quantity(value[3]))
    raise ConfigError("unsupported or malformed constraint")


def scope(value, target):
    keys(value, ("skills", "permissions", "egress", "constraints", "budgets"))
    budgets = []
    seen = set()
    for budget in items(value["budgets"]):
        keys(budget, ("resource", "unit", "available", "status"))
        resource = identifier(budget["resource"])
        if resource in seen:
            raise ConfigError("duplicate resource budget")
        seen.add(resource)
        if budget["status"] not in ("Open", "Closed", "Exhausted"):
            raise ConfigError("unsupported budget status")
        budgets.append(record("ResourceBudget", resource, identifier(budget["unit"]),
                              quantity(budget["available"]), Symbol(budget["status"])))
    return record("PolicyScope", record("target", target),
                  record("skills", identifiers(value["skills"])),
                  record("permissions", identifiers(value["permissions"])),
                  record("egress", identifiers(value["egress"])),
                  record("constraints", [constraint(c) for c in items(value["constraints"], 64)]),
                  record("budgets", budgets))


def allowed_file(value):
    name = identifier(value)
    path = Path(name)
    if not path.is_absolute() or str(path.resolve(strict=True)) != name:
        raise ConfigError("allowed files must use canonical absolute paths without symlinks")
    if not stat.S_ISREG(path.stat().st_mode):
        raise ConfigError("allowed file is not a regular file")
    return name


def destination_metadata(value):
    """Resolve explicit destination data to requirements, never permission grants.

    IRC routing must use this same normalization at the dispatch boundary (F1.11).
    IRC metadata alone does not enable network dispatch.
    """
    keys(value, ("channel", "recipient"), optional=("server", "port"))
    channel = identifier(value["channel"])
    recipient = identifier(value["recipient"])
    if channel == "irc":
        keys(value, ("channel", "recipient", "server", "port"))
        server = identifier(value["server"]).lower()
        # A bounded ASCII DNS name or canonical IPv4 literal. No URL, wildcard,
        # credentials, implicit port, DNS lookup or server-specific case mapping.
        labels = server.split(".")
        if (len(server) > 253 or any(not re.fullmatch(
                r"[a-z0-9](?:[a-z0-9-]{0,61}[a-z0-9])?", label) for label in labels)):
            raise ConfigError("IRC server must be an ASCII DNS name or IPv4 address")
        if re.fullmatch(r"[0-9.]+", server):
            try:
                server = str(ipaddress.IPv4Address(server))
            except ipaddress.AddressValueError as exc:
                raise ConfigError("invalid IRC IPv4 address") from exc
        port = value["port"]
        if type(port) is not int or not 1 <= port <= 65535:
            raise ConfigError("IRC port must be an integer from 1 to 65535")
        # Mirror Core start_irc's optional # prefix. Preserve channel spelling:
        # do not assume the connected server's IRC casemapping rules.
        if not recipient.startswith("#"):
            recipient = "#" + recipient
        if len(recipient) > 50 or not re.fullmatch(r"#[A-Za-z0-9_#.-]+", recipient):
            raise ConfigError("IRC recipient must be a bounded #channel name")
        egress = identifier("irc:" + server + ":" + str(port) + ":" + recipient)
        permission = identifier("channels.send:" + egress)
        return record("HostDestination", record("channel", channel),
                      record("recipient", recipient), record("server", server),
                      record("port", port),
                      record("permissions", ["channels.send", permission]),
                      record("egress", [egress]))
    keys(value, ("channel", "recipient"))
    if channel != "local" or recipient != "stdout":
        raise ConfigError("unsupported destination; expected local/stdout or IRC channel")
    return record("HostDestination", record("channel", channel),
                  record("recipient", recipient),
                  record("permissions", ["channels.send", "channels.send:local:stdout"]),
                  record("egress", ["local:stdout"]))


# Example: {"skill": "write-file", "arguments": ["/srv/w"]} grants writes under
# /srv/w only when "/srv/w" is the configured writable_root.
def root_binding(skill, arguments, root):
    if root is None or len(arguments) != 1 or arguments[0] != root:
        raise ConfigError(skill + " requires the configured writable_root as its one argument")
    kind = "files.write" if skill == "write-file" else "files.append"
    permissions = [kind, kind + ":" + root]
    for permission in permissions:
        identifier(permission)
    return "execute-skill", permissions


def binding(command, frame_id, allowed_files, destination=None, root=None):
    keys(command, ("skill", "arguments"), optional=("candidate",))
    skill = command["skill"]
    arguments = items(command["arguments"])
    egress = []
    if skill == "read-file":
        if len(arguments) != 1 or arguments[0] not in allowed_files:
            raise ConfigError("read-file requires one explicitly allowed canonical path")
        candidate = "execute-skill"
        permissions = ["files.read", "files.read:" + arguments[0]]
        # Permission identifiers obey the same bounds as the typed policy gate.
        for permission in permissions:
            identifier(permission)
    elif skill in ROOT_SKILLS:
        candidate, permissions = root_binding(skill, arguments, root)
    elif skill == "show-current-frame":
        if arguments:
            raise ConfigError("show-current-frame accepts no arguments")
        candidate = "search-knowledge"
        permissions = ["frames.read"]
    elif skill == "verify-relation":
        if arguments:
            raise ConfigError("verify-relation accepts no arguments")
        candidate = "verify-frame-state"
        permissions = ["frames.verify"]
    elif skill == "host-maintenance":
        sweep = ("memory-rent", "recharge-accounting", "episode-replay")
        restructuring = ("memory-compression", "memory-reencoding", "evidence-restructuring")
        if len(arguments) != 1 or arguments[0] not in sweep + restructuring:
            raise ConfigError("host-maintenance requires one declared operation")
        candidate = "defer" if arguments[0] in sweep else "self-improve"
        arguments = [Symbol(arguments[0])]
        permissions = ["maintenance." + str(arguments[0])]
    elif skill == "send":
        if len(arguments) != 1:
            raise ConfigError("send requires one text argument")
        validate_send_text(arguments[0])
        metadata = dict(destination_metadata(destination)[1:])
        candidate = "respond"
        permissions = metadata["permissions"]
        egress = metadata["egress"]
    else:
        raise ConfigError("unsupported skill")
    # An explicit candidate selects only a catalog-approved mapping. Omission
    # preserves existing defaults; it cannot change handler requirements.
    supported_candidates = ("respond", "ask-clarification") if skill == "send" else (candidate,)
    candidate = command.get("candidate", candidate)
    if type(candidate) is not str or candidate not in supported_candidates:
        raise ConfigError("unsupported candidate/handler mapping")
    # Requirements come from the trusted catalog, never command-supplied grants.
    # One invocation costs one command unit, not tokens/bytes or settled usage.
    operation = record("PolicyOperation", record("candidate", Symbol(candidate)),
                       record("target", frame_id), record("skill", skill),
                       record("permissions", permissions), record("egress", egress),
                       record("costs", [record("ResourceCost", "commands", "units", 1)]))
    request = record("AdmissionRequest", Symbol("propose-candidate"),
                     Symbol("current-frame"), Symbol(candidate))
    return record("HostCommandBinding", record(skill, *arguments), request, operation)


def build_config(value):
    """Build typed data only. No policy is inferred from model text or defaults."""
    keys(value, ("version", "frame_id", "allowed_files", "global", "frame", "commands"),
         optional=("destination", "completion_criterion", "idle_maintenance", "trace_printing",
                   "writable_root"))
    if type(value["version"]) is not int or value["version"] != 1:
        raise ConfigError("unsupported host configuration version")
    # Optional for existing read-only configurations, but never default a
    # supplied incomplete/null destination. Validate before any installation.
    # Declaring a destination alone must not add grants or executable work.
    if "destination" in value:
        destination_metadata(value["destination"])
    completion_policy(value)
    trace_printing_config(value)
    if "idle_maintenance" in value:
        build_idle_config(value, "validation-session")
    frame_id = identifier(value["frame_id"])
    files = [allowed_file(path) for path in identifiers(value["allowed_files"])]
    global_scope = scope(value["global"], Symbol("Global"))
    frame_scope = scope(value["frame"], record("FrameTarget", frame_id))
    root = writable_root(value["writable_root"]) if "writable_root" in value else None
    bindings = [binding(command, frame_id, files, value.get("destination"), root)
                for command in items(value["commands"])]
    encoded_commands = [encode(row[1]) for row in bindings]
    if len(set(encoded_commands)) != len(encoded_commands):
        raise ConfigError("duplicate command binding")
    return encode(record("HostDispatchConfig", global_scope, frame_scope, bindings))


# Example: trace_printing={"enabled": True, "max_chars": 6000} grants no command permissions.
def trace_printing_config(value):
    settings = value.get("trace_printing", {})
    keys(settings, (), optional=("enabled", "max_chars"))
    enabled = settings.get("enabled", False)
    limit = settings.get("max_chars", 12000)
    if type(enabled) is not bool or type(limit) is not int or not 256 <= limit <= 12000:
        raise ConfigError("trace_printing requires a boolean enabled and integer max_chars in 256..12000")
    return encode(record("TracePrintConfig", Symbol("True" if enabled else "False"), limit))


# Example: idle grants name the real operation session and never a placeholder frame.
# Sleep sweeps that may run without a task frame, under the session's own scope.
IDLE_SWEEP_OPERATIONS = ("memory-rent", "recharge-accounting", "episode-replay")


def build_idle_config(value, session):
    identifier(session)
    idle = value["idle_maintenance"]
    keys(idle, ("session", "commands"))
    commands = items(idle["commands"])
    if not 1 <= len(commands) <= len(IDLE_SWEEP_OPERATIONS):
        raise ConfigError("idle maintenance requires one to three sweep bindings")
    operations = []
    for command in commands:
        if (not isinstance(command, dict) or command.get("skill") != "host-maintenance"
                or not isinstance(command.get("arguments"), list) or len(command["arguments"]) != 1
                or command["arguments"][0] not in IDLE_SWEEP_OPERATIONS):
            raise ConfigError("idle maintenance supports only host sweep operations")
        operations.append(command["arguments"][0])
    if len(set(operations)) != len(operations):
        raise ConfigError("duplicate idle maintenance operation")
    target = record("SessionTarget", session)
    return encode(record("IdleMaintenanceConfig", scope(value["global"], Symbol("Global")),
                         scope(idle["session"], target),
                         [binding(command, target, []) for command in commands]))


# Example: older profiles remain open; IRC submission must be explicitly accepted.
def completion_policy(value):
    criterion = value.get('completion_criterion', 'Disabled')
    allowed = ('Disabled', 'LocalAccepted', 'TransportSubmission', 'RecipientAcknowledged')
    if criterion not in allowed:
        raise ConfigError('unsupported completion_criterion')
    if criterion == 'Disabled':
        return encode(record('CompletionPolicy', Symbol(criterion), ''))
    destination = value.get('destination')
    if not destination:
        raise ConfigError('completion requires an explicit destination')
    metadata = dict(destination_metadata(destination)[1:])
    if ((criterion == 'LocalAccepted' and metadata['channel'] != 'local')
            or (criterion == 'TransportSubmission' and metadata['channel'] != 'irc')):
        raise ConfigError('completion criterion does not match destination channel')
    return encode(record('CompletionPolicy', Symbol(criterion), metadata['egress'][0]))


def read_config(path):
    path = Path(path)
    if not path.is_absolute():
        raise ConfigError("host configuration path must be absolute")
    with path.open(encoding="utf-8") as stream:
        data = stream.read(65537)
    if len(data.encode("utf-8")) > 65536:
        raise ConfigError("host configuration exceeds 64 KiB")
    return json.loads(data, object_pairs_hook=unique_object)


