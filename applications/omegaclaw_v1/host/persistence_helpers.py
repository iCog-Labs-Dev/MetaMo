"""Parsing of MetaMo's saved motivational state; no provider and no executable reader."""
import json
import re

from host_helpers import unit_score

SNAPSHOT = re.compile(r'MOTIVOS_STATE_V1\s+time:\s*[^()\r\n]+?\s+G:\s*(.*?)\s+AG:\s*(.*?)\s+M:\s*(.*?)\s+S:\s*(.*?)\s*')
ROW = re.compile(r'\(\s*([a-z-]+)\s+([A-Za-z_][A-Za-z0-9_-]{0,63})\s+([+-]?(?:\d+(?:\.\d*)?|\.\d+)(?:[eE][+-]?\d+)?)\s*\)')
KINDS = ('goal', 'anti-goal', 'modulator', 'self-metric')


# The one MOTIVOS_STATE_V1 payload in raw: direct text, a quoted occurrence in the
# memory query text, or the single matching row of query rows. None if not exactly one.
# Example: snapshot_payload([['time', 'MOTIVOS_STATE_V1 ...']]) -> 'MOTIVOS_STATE_V1 ...'
def snapshot_payload(raw):
    if isinstance(raw, list):
        if len(raw) > 64 or any(not isinstance(row, list) or len(row) != 2 or not isinstance(row[1], str)
                                for row in raw):
            return None
        documents = [row[1] for row in raw if row[1].startswith('MOTIVOS_STATE_V1 ')]
        return snapshot_payload(documents[0]) if len(documents) == 1 else None
    if not isinstance(raw, str) or len(raw) > 65536:
        return None
    if raw.strip().startswith('MOTIVOS_STATE_V1 '):
        return raw.strip()
    candidates = []
    for token in re.findall(r'"(?:[^"\\]|\\.)*"', raw):
        try:
            value = json.loads(token)
        except ValueError:
            continue
        if value.startswith('MOTIVOS_STATE_V1 '):
            candidates.append(value)
    return candidates[0] if len(candidates) == 1 else None


# Parses one complete legacy snapshot into canonical MeTTa text for an explicit
# sread. Ambiguous, malformed or out-of-range input gives '()'; choosing the
# latest durable snapshot remains a host persistence concern.
# Example: parseMotivosState('MOTIVOS_STATE_V1 time:t G:((goal progress 0.4)) AG:() M:() S:()')
#          -> '((goal progress 0.4))'
def parseMotivosState(raw):
    payload = snapshot_payload(raw)
    match = SNAPSHOT.fullmatch(payload) if payload else None
    if not match:
        return '()'
    entries, seen = [], set()
    for section, kind in zip(match.groups(), KINDS):
        section = section.strip()
        if not (section.startswith('(') and section.endswith(')')):
            return '()'
        content = section[1:-1].strip()
        while content:
            item = ROW.match(content)
            if not item:
                return '()'
            actual, name, number = item.groups()
            value = float(number)
            if actual != kind or not unit_score(value) or (kind, name) in seen or len(entries) >= 256:
                return '()'
            seen.add((kind, name))
            entries.append('(%s %s %s)' % (kind, name, value))
            content = content[item.end():].strip()
    return '(' + ' '.join(entries) + ')'
