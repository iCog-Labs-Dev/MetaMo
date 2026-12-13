"""Ingress text parsing. Routing rules live in host_ingress.metta and the locked
transactions in host_ingress.pl; nothing here crosses into Prolog."""

import json
import re


# Example: correction: {"session":"s","commitment":"c","plan":"p","step":"2","revision":0,"path":"report.txt"}
def parse_correction(message):
    """Validate bounded correlation data; a proposed path carries no permission."""
    def unique_fields(pairs):
        result = dict(pairs)
        if len(result) != len(pairs):
            raise ValueError('duplicate correction field')
        return result

    try:
        data = json.loads(message.strip().partition(':')[2], object_pairs_hook=unique_fields)
        fields = {'session', 'commitment', 'plan', 'step', 'revision', 'path'}
        if not isinstance(data, dict) or set(data) != fields:
            return None
        for field in fields - {'revision'}:
            value = data[field]
            if (not isinstance(value, str) or not value.strip() or len(value) > 256
                    or any(ord(char) < 32 for char in value)):
                return None
            value.encode('utf-8')
        if type(data['revision']) is not int or not 0 <= data['revision'] <= 9007199254740991:
            return None
        return data
    except (ValueError, TypeError, UnicodeEncodeError, RecursionError):
        return None


# Example: only IRC's transport envelope turns 'Nahom: hello' into 'hello'.
def normalize_transport(message, channel):
    """Return sender/body or a Held reason without interpreting message content.

    Core joins IRC messages with an unescaped ' | '. Its flattened batches are
    ambiguous, including a single body containing that delimiter; hold the whole
    input rather than invent boundaries or apply partial lifecycle changes.
    """
    if classify_message(message) == 'InvalidInput':
        return '', '', 'InvalidInput'
    if channel != 'irc':
        return '', message, ''
    if ' | ' in message:
        return '', '', 'AmbiguousIrcBatch'
    sender, separator, body = message.partition(': ')
    if (not separator or not re.fullmatch(r'[A-Za-z\[\]\\`_^{|}][A-Za-z0-9\[\]\\`_^{|}-]*', sender)
            or '\r' in message or '\n' in message):
        return '', '', 'InvalidIrcEnvelope'
    if classify_message(body) == 'InvalidInput':
        return '', '', 'InvalidInput'
    return sender, body, ''


# Example: classify_message('follow-up: use the second section') -> FollowUp.
def classify_message(message):
    """Recognize an explicit, bounded same-task marker without semantic guessing."""
    if not isinstance(message, str) or not message.strip() or len(message) > 4096:
        return 'InvalidInput'
    if '\x00' in message:
        return 'InvalidInput'
    try:
        message.encode('utf-8')
    except UnicodeEncodeError:
        return 'InvalidInput'
    prefix, separator, body = message.strip().partition(':')
    kinds = {'follow-up': 'FollowUp', 'cancel': 'Cancel', 'replace': 'Replace',
             'correction': 'Correction', 'relation': 'RelationAnswer'}
    if prefix.casefold() not in kinds or not separator:
        return 'NewTask'
    if prefix.casefold() == 'correction':
        return 'Correction' if parse_correction(message) is not None else 'InvalidInput'
    if prefix.casefold() == 'relation':
        return 'RelationAnswer' if body.strip().casefold() in ('yes', 'no') else 'InvalidInput'
    return kinds[prefix.casefold()] if body.strip() else 'InvalidInput'


# Example: parse_transport('Nahom: follow-up: more', 'irc') keeps the IRC sender.
def parse_transport(message, channel):
    """Parse live transport input; Held when the envelope is ambiguous or invalid."""
    sender, body, reason = normalize_transport(message, channel)
    if reason:
        return '(HostInput Held ' + reason + ')'
    return parse_input(body, (str(channel), sender, message))


# Example: parse_input('follow-up: include examples') -> (ParsedInput FollowUp ...).
def parse_input(message, transport=None):
    """Classify text and attach its transport provenance; never evaluate it."""
    from host_records import Symbol, encode, record
    kind = classify_message(message)
    if kind == 'InvalidInput':
        return '(HostInput Held InvalidInput)'
    metadata = record('TransportInput', *(transport or ('host', '', message)))
    return encode(record('ParsedInput', Symbol(kind), message, metadata))


# Example: correction_request('correction: {...}') -> (CorrectionRequest TARGET PATH).
def correction_request(message):
    """Bounded correlation data for a correction; the path carries no permission."""
    from host_records import encode, record
    data = parse_correction(message) if classify_message(message) == 'Correction' else None
    if data is None:
        return '(HostInput Held InvalidInput)'
    target = record('CorrectionTarget', *(data[key] for key in
                    ('session', 'commitment', 'plan', 'step', 'revision')))
    return encode(record('CorrectionRequest', target, data['path']))


# Example: cancel_change('cancel: no longer needed') -> (Abandoned "no longer needed").
def cancel_change(message):
    from host_records import encode, record
    if classify_message(message) != 'Cancel':
        return '(HostInput Held InvalidInput)'
    return encode(record('Abandoned', message.strip().partition(':')[2].strip()))


# Example: replace_change('replace: summarize B') names a distinct successor.
def replace_change(message):
    from uuid import uuid4
    from host_records import encode, record
    if classify_message(message) != 'Replace':
        return '(HostInput Held InvalidInput)'
    summary = message.strip().partition(':')[2].strip()
    return encode(record('Superseded', str(uuid4()), summary, 'Explicit user replacement'))


# Example: relation_answer('relation: no') -> (RelationAnswer Refuted).
def relation_answer(message):
    """Map an explicit yes/no answer to user evidence; anything else is held."""
    if classify_message(message) != 'RelationAnswer':
        return '(HostInput Held InvalidInput)'
    answer = message.strip().partition(':')[2].strip().casefold()
    return '(RelationAnswer ' + ('Confirmed' if answer == 'yes' else 'Refuted') + ')'
