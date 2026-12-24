"""Local channel for offline runs and tests: explicit JSON inbox, stdout outbox, no network.

The host's channel code calls start_local, getLastMessage and send_message by
module name when the channel is `local`; MetaMo supplies this module.
"""
import json
import os
from pathlib import Path

_messages = []


# Loads at most 32 bounded messages from the file named by OMEGACLAW_LOCAL_INPUT.
# Example: OMEGACLAW_LOCAL_INPUT=inbox.json with ["hi"] -> start_local() == 1
def start_local():
    global _messages
    path = os.environ.get('OMEGACLAW_LOCAL_INPUT')
    if not path:
        raise ValueError('Set OMEGACLAW_LOCAL_INPUT to a local JSON message list')
    raw = Path(path).read_text(encoding='utf-8')
    if len(raw) > 65536:
        raise ValueError('local inbox too large')
    messages = json.loads(raw)
    if (not isinstance(messages, list) or len(messages) > 32 or
            any(not isinstance(item, str) or len(item) > 4096 for item in messages)):
        raise ValueError('expected at most 32 bounded text messages')
    _messages = list(messages)
    return 1


# Example: after start_local() with ["hi"], getLastMessage() -> "hi", then ""
def getLastMessage():
    return _messages.pop(0) if _messages else ''


# Writes one JSON line to stdout; a completed write and flush is the only acceptance.
# Example: send_message("hi") prints {"channel": "local", "message": "hi"}
def send_message(message):
    print(json.dumps({'channel': 'local', 'message': str(message)}), flush=True)
    # A completed stdout write/flush is the only acceptance this channel observes.
    # Let write/flush exceptions propagate: partial output may already exist.
    # This constant contains no message text and is parsed by the MeTTa handler.
    return '(SendObservation "local:stdout" Accepted)'
