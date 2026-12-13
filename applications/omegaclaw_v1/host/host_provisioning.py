"""Session provisioning: installs parsed host configuration into the dispatcher.

host_dispatch_config.py parses and validates configuration; this module holds the
startup state and installs it through locked predicates in host_provisioning.pl.
Call only from trusted host startup and admission code, never from a model skill.
"""
from host_dispatch_config import (build_config, build_idle_config, completion_policy,
                                  destination_metadata, read_config, trace_printing_config)
from host_records import ConfigError, Symbol, encode, identifier, identifiers, record


_startup_config = None
_startup_installed = False
_startup_checked = False


# Example: startup without a profile explicitly disables automatic trace printing.
def startup_trace_printing():
    return trace_printing_config(_startup_config or {})


# Example: automatic preparation uses only the explicitly configured destination.
def response_destination():
    import copy
    return copy.deepcopy((_startup_config or {}).get('destination'))


def startup_channel_diagnostics(config, channel, route=None):
    """Check recorded configuration against Core; never grant or send anything.

    Called before first-frame installation, after Core has configured channels.
    Diagnostics contain fixed instructions, never configuration values/secrets.
    Read-only profiles remain valid; missing reply setup is informational.
    Final feasibility, connection availability and route freshness belong to Core.
    """
    destination = config.get('destination') if config else None
    expected = dict(destination_metadata(destination)[1:]) if destination else None
    if expected and expected['channel'] != channel:
        raise ConfigError('StartupChannelMismatch: match host destination.channel to Core commchannel; no policy installed')
    if channel != 'irc':
        return []
    if expected:
        try:
            actual = dict(destination_metadata(dict(channel='irc', server=route['server'],
                          port=route['port'], recipient=route['recipient']))[1:])
        except (ConfigError, KeyError, TypeError):
            raise ConfigError('StartupIrcRouteUnavailable: initialize the matching Core IRC adapter before policy installation') from None
        if actual['egress'] != expected['egress']:
            raise ConfigError('StartupIrcDestinationMismatch: match host server, port and recipient to the Core IRC route; no policy installed')
    if config is None:
        return ['MissingReplyPolicy: supply --host-config /absolute/path/host.json to enable explicitly authorized replies; dispatch remains closed']
    if expected is None:
        return ['MissingReplyDestination: read-only profile retained; add an explicit IRC destination, both-scope send policy and reply binding to enable replies']
    diagnostics = []
    for name in ('global', 'frame'):
        policy = config[name]
        if ('send' not in policy['skills']
                or not set(expected['permissions']) <= set(policy['permissions'])
                or not set(expected['egress']) <= set(policy['egress'])):
            diagnostics.append('MissingReplyPolicy: explicitly configure send skill, generic and destination-specific permissions, and exact egress in the ' + name + ' scope; no grants added')
    if not any(row['skill'] == 'send' and row.get('candidate', 'respond') == 'respond'
               for row in config['commands']):
        diagnostics.append('MissingReplyBinding: configure an exact respond/send command or queue a trusted prepared reply; automatic preparation requires a validated conversational task')
    return diagnostics


def configure_startup(path=None):
    """Read trusted startup configuration once, before starting external services.

    frame_id="current-frame" is a template for admitted task owners. A concrete
    ID stays pinned to that frame. Arbitrary frame switches never retarget grants.
    """
    import os
    global _startup_config, _startup_installed, _startup_checked
    selected = path if path is not None else os.environ.get('OMEGACLAW_HOST_CONFIG')
    config = read_config(selected) if selected else None
    if config is not None:
        build_config(config)
    _startup_config = config
    _startup_installed = False
    _startup_checked = False
    return 1


def provision(path):
    """Replace this session's policies/bindings; raise on any setup failure.

    Call only from trusted host startup/admission code. No module import, model
    output, or environment variable automatically installs permission grants.
    """
    config = read_config(path)
    source = build_config(config)
    import janus
    result = janus.query_once('hostInstallConfig(Source, CompletionSource)',
                              {'Source': source, 'CompletionSource': completion_policy(config)})
    if not result.get("truth", False):
        raise ConfigError("host configuration rejected; load composition and initialize dispatch first")
    return encode(record("HostDispatchConfigured", config["frame_id"], len(config["commands"])))


# Example: startup can install/revoke idle grants before the first user frame exists.
def provision_idle():
    import janus
    if _startup_config is None or "idle_maintenance" not in _startup_config:
        return int(janus.query_once('hostRevokeIdleMaintenance').get('truth', False))
    current = janus.query_once('hostIdleOwner(Session, Owner)')
    if not current.get('truth', False):
        return 1  # A task or new input makes the idle scope inapplicable.
    source = build_idle_config(_startup_config, current['Session'])
    installed = janus.query_once('hostInstallIdle(OwnerSource, Source)',
                                 {'OwnerSource': current['Owner'], 'Source': source})
    if not installed.get('truth', False):
        raise ConfigError('idle maintenance configuration rejected')
    return 1


# Example: an unchanged owner retains tickets; a replacement receives fresh bindings.
def provision_admitted_task():
    """Install only for an admitted open owner, rechecked atomically at installation."""
    import janus
    current = janus.query_once('hostTaskOwnerState(State, Source)')
    if not current.get('truth', False):
        raise ConfigError('task provisioning ownership check failed')
    if current['State'] == 'Retained' and not _startup_installed:
        current['State'] = 'Ready'
    if current['State'] != 'Ready':
        if current['State'] == 'NoAdmittedCommitment':
            provision_idle()
        return encode(record('TaskProvisioning', Symbol(current['State'])))
    try:
        provision_startup(expected_owner=current['Source'])
    except ConfigError as error:
        if str(error) == 'configured frame does not match the active Core frame':
            return '(TaskProvisioning TargetMismatch)'
        raise
    if _startup_config is None:
        clear_task_policy()
    status = 'Installed' if _startup_config is not None else 'MissingConfiguration'
    return encode(record('TaskProvisioning', Symbol(status)))


# Example: removing automatic task configuration revokes its old bindings.
def clear_task_policy():
    import janus
    result = janus.query_once('hostClearTaskPolicy')
    if not result.get('truth', False):
        raise ConfigError('task policy revocation failed')


def provision_startup(expected_owner=None):
    """Install a checked task owner, or once for explicit standalone host setup."""
    import copy
    import re
    import janus
    global _startup_installed, _startup_checked
    if (expected_owner is None and _startup_installed) or (_startup_config is None and _startup_checked):
        return 1
    current = janus.query_once('hostStartupFrame(Frame, Channel, Symbolic)')
    frame = current.get('Frame')
    if frame == []:
        return 1  # No active frame yet; missing bindings keep admission closed.
    if not current.get('truth') or not isinstance(frame, str) or not frame:
        raise ConfigError('startup requires a valid active Core frame')
    if not _startup_checked:
        route = None
        if current.get('Channel') == 'irc' and _startup_config and _startup_config.get('destination'):
            from host_routes import irc_transport
            try:
                route = irc_transport().route_snapshot()
            except RuntimeError:
                pass  # Report a fixed, credential-free diagnostic below.
        diagnostics = startup_channel_diagnostics(_startup_config, current.get('Channel'), route)
        for diagnostic in diagnostics:
            print('[HostStartup] ' + diagnostic)
        _startup_checked = True
    if _startup_config is None:
        return 1
    configured = _startup_config['frame_id']
    if configured != 'current-frame' and configured != frame:
        raise ConfigError('configured frame does not match the active Core frame')
    if current['Symbolic'] == 1:
        # Serialize only safe native identifiers; never interpret config as code.
        if not re.fullmatch(r'[A-Za-z_][A-Za-z0-9_-]*', frame):
            raise ConfigError('unsupported native frame identifier')
        frame = Symbol(frame)
    config = copy.deepcopy(_startup_config)
    config['frame_id'] = frame
    source = build_config(config)
    # The predicate guards the native target, owner and installation with one lock.
    inputs = {'Source': source, 'CompletionSource': completion_policy(config),
              'OwnerSource': expected_owner or ''}
    installed = janus.query_once('hostInstallStartupConfig(Source, CompletionSource, OwnerSource)',
                                 inputs)
    if not installed.get('truth', False):
        raise ConfigError('startup policy installation failed or active frame changed')
    _startup_installed = True
    return 1
