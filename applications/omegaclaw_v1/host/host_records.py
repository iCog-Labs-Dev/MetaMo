"""Encoding and validation shared by host configuration, ingress and preparation.

Pure functions: nothing here reads Core state, calls a provider or crosses into Prolog.
"""
import json


# Shared configured/prepared reply bound, measured in Unicode characters.
MAX_SEND_TEXT_CHARS = 15_000


class ConfigError(ValueError):
    pass


class Symbol(str):
    """Internal closed-vocabulary MeTTa symbol; configuration cannot create one."""


def record(tag, *fields):
    return [Symbol(tag), *fields]


def encode(value):
    if isinstance(value, Symbol):
        return str(value)
    if isinstance(value, str):
        return json.dumps(value, ensure_ascii=False)
    if type(value) is int:
        return str(value)
    if isinstance(value, list):
        return "(" + " ".join(encode(item) for item in value) + ")"
    raise ConfigError("unsupported configuration value")


def keys(value, required, optional=()):
    if (not isinstance(value, dict) or not set(required).issubset(value)
            or not set(value).issubset(set(required) | set(optional))):
        raise ConfigError("expected required fields: " + ", ".join(required)
                          + "; optional fields: " + ", ".join(optional))


def identifier(value):
    if (not isinstance(value, str) or not value.strip() or len(value) > 256
            or any(ord(char) < 32 for char in value)):
        raise ConfigError("expected a nonempty identifier of at most 256 characters")
    return value


def quantity(value):
    if type(value) is not int or not 0 <= value <= 9007199254740991:
        raise ConfigError("resource amounts must be nonnegative safe integers")
    return value


def items(value, limit=128):
    if not isinstance(value, list) or len(value) > limit:
        raise ConfigError(f"expected a list of at most {limit} entries")
    return value


def identifiers(value):
    result = [identifier(item) for item in items(value)]
    if len(result) != len(set(result)):
        raise ConfigError("duplicate identifier")
    return result


def validate_send_text(text):
    """Shared bounds for configured and prepared send text; no execution."""
    if (type(text) is not str or not text.strip() or len(text) > MAX_SEND_TEXT_CHARS
            or any(ord(c) < 32 and c not in "\n\t" for c in text)):
        raise ConfigError(f"send requires nonblank text of at most {MAX_SEND_TEXT_CHARS} characters")
    return text


def unique_object(pairs):
    result = {}
    for key, value in pairs:
        if key in result:
            raise ConfigError("duplicate JSON key: " + key)
        result[key] = value
    return result
