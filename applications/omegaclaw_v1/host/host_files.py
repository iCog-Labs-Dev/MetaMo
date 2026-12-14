"""Sandboxed file writes under one host-configured writable root.

The host names the root in trusted configuration. Model text only proposes a
path and content; these functions resolve the path inside the root and check
the filesystem again when the write runs. Nothing here grants permission.
"""
import os
import stat

from host_records import ConfigError, encode, identifier


MAX_WRITE_BYTES = 65536
MAX_FILE_BYTES = 1048576


# Example: writable_root("/srv/omegaclaw") returns it when it is a canonical
# directory; "/srv/link" (a symlink) or "/srv/file.txt" raises ConfigError.
def writable_root(value):
    root = identifier(value)
    if not os.path.isabs(root) or os.path.realpath(root) != root:
        raise ConfigError("writable_root must be a canonical absolute path without symlinks")
    if not os.path.isdir(root):
        raise ConfigError("writable_root must be an existing directory")
    return root


# Example: within_root("/srv/w", "/srv/w/a.txt") is True; "/srv/w" itself and
# "/srv/wx/a.txt" are False.
def within_root(root, path):
    return path != root and os.path.commonpath([root, path]) == root


# Example: resolve_write_path("/srv/w", "notes.txt") -> "/srv/w/notes.txt";
# "../x" or "/etc/passwd" raises ConfigError. Lexical only: write_file rechecks.
def resolve_write_path(root, reference):
    identifier(reference)
    if reference != reference.strip() or "\x00" in reference:
        raise ConfigError("invalid write reference")
    joined = reference if os.path.isabs(reference) else os.path.join(root, reference)
    path = os.path.normpath(joined)
    identifier(path)
    path.encode("utf-8")
    if not within_root(root, path):
        raise ConfigError("write path is outside the writable root")
    return path


# Example: resolve_write_reference("/srv/w", "a.txt") -> "\"/srv/w/a.txt\"";
# an escaping reference -> "\"\"", which no step validation accepts.
def resolve_write_reference(root, reference):
    try:
        return encode(resolve_write_path(root, reference))
    except (ConfigError, ValueError, TypeError, OSError):
        return '""'


# Example: validate_write_content("hello\n") returns it; a NUL byte or more than
# MAX_WRITE_BYTES of UTF-8 raises ConfigError.
def validate_write_content(content):
    if type(content) is not str or "\x00" in content:
        raise ConfigError("write content must be text")
    if len(content.encode("utf-8")) > MAX_WRITE_BYTES:
        raise ConfigError(f"write content exceeds {MAX_WRITE_BYTES} bytes")
    return content


# Example: write_content_valid("hi") -> 1; 5, "a\x00b" or 65537 bytes -> 0.
# MeTTa-facing, so it returns an integer rather than a Python bool.
def write_content_valid(content):
    try:
        validate_write_content(content)
        return 1
    except ConfigError:
        return 0


# Example: path_within_root("/srv/w", "/srv/w/a.txt") -> 1; "/etc/x" -> 0.
def path_within_root(root, path):
    try:
        return int(within_root(root, path))
    except (TypeError, ValueError):
        return 0


# Example: the parent of /srv/w/sub/a.txt must be an existing real directory
# inside the root; a symlinked "sub" fails here even if it points inside.
def _parent_ready(root, path):
    parent = os.path.dirname(path)
    return (os.path.realpath(parent) == parent and os.path.isdir(parent)
            and (parent == root or within_root(root, parent)))


# Example: an existing FIFO or directory at the target is refused before open,
# so opening it can neither block nor truncate something that is not a file.
def _existing_kind(path):
    try:
        mode = os.lstat(path).st_mode
    except FileNotFoundError:
        return "Missing"
    if stat.S_ISLNK(mode):
        return "SymlinkRejected"
    return "Regular" if stat.S_ISREG(mode) else "NotRegularFile"


# Example: write_file("/srv/w", "/srv/w/a.txt", "hi", False)
# -> ["ok", "write-file: wrote 2 bytes to /srv/w/a.txt"];
# write_file("/srv/w", "/etc/x", "hi", False) -> ["error", "OutsideWritableRoot"].
def write_file(root, path, content, append):
    """Write or append text inside the root, refusing symlinks and size overflow.

    Called only by the dispatch execute hook for an admitted, gated command.
    Returns ["ok", summary] or ["error", Reason]; it never raises to Core.
    """
    try:
        validate_write_content(content)
    except ConfigError:
        return ["error", "ContentTooLarge"]
    try:
        if writable_root(root) != root or resolve_write_path(root, path) != path:
            return ["error", "OutsideWritableRoot"]
    except ConfigError:
        return ["error", "OutsideWritableRoot"]
    if not _parent_ready(root, path):
        return ["error", "DirectoryUnavailable"]
    kind = _existing_kind(path)
    if kind not in ("Missing", "Regular"):
        return ["error", kind]
    data = content.encode("utf-8")
    flags = os.O_WRONLY | os.O_CREAT | os.O_NOFOLLOW | os.O_NONBLOCK
    try:
        descriptor = os.open(path, flags | (os.O_APPEND if append else 0), 0o644)
    except OSError:
        return ["error", "WriteFailed"]
    try:
        info = os.fstat(descriptor)
        if not stat.S_ISREG(info.st_mode):
            return ["error", "NotRegularFile"]
        total = (info.st_size if append else 0) + len(data)
        if total > MAX_FILE_BYTES:
            return ["error", "FileTooLarge"]
        if not append:
            os.ftruncate(descriptor, 0)
        view = memoryview(data)
        while view:
            view = view[os.write(descriptor, view):]
    except OSError:
        return ["error", "WriteFailed"]
    finally:
        os.close(descriptor)
    verb = "appended" if append else "wrote"
    skill = "append-file" if append else "write-file"
    return ["ok", f"{skill}: {verb} {len(data)} bytes to {path}"]
