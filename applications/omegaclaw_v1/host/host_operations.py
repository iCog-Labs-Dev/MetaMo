"""Trusted operation capture and bounded response preparation.

Policy evaluation and selection live in MeTTa. This bridge neither provisions
permissions nor executes commands. Use only in the serialized host interpreter.
"""

import json
import copy
import hashlib

import host_requirements
from host_preparation import _response_evidence, prepare_response


_pending_response = None
_automatic_attempt = None
_requirements_attempt = None
_read_plan_attempt = None


# Example: successful read queuing preserves Files for later no-tool checks.
def _retain_read_requirement(owner):
    import janus
    result = janus.query_once('hostRetainReadRequirement(ExpectedOwner)', {'ExpectedOwner': owner})
    return result.get('truth', False)


# Example: publication rejects a provider result after input, policy or route changes.
def _publish_requirements(current, result, request):
    import janus
    from host_records import encode, record, Symbol
    assessment = record('RequirementAssessment', Symbol(result['status']), Symbol(result['reason']))
    response = janus.query_once(
        'hostPublishRequirements(ExpectedOwner, Epoch, Snapshot, PriorSource, '
        'ContinuationSource, WorkSource, AssessmentSource, RequestSource)',
        dict(ExpectedOwner=current['Owner'], Epoch=current['Epoch'], Snapshot=current['Snapshot'],
             PriorSource=current['PriorSource'], ContinuationSource=current['ContinuationSource'],
             WorkSource=encode([Symbol(item) for item in result['required_work']]),
             AssessmentSource=encode(assessment), RequestSource=encode(request)))
    return response.get('truth', False)


# Example: idle cycles reuse even an uncertain assessment without another provider call.
def _refresh_requirements(current, request):
    global _requirements_attempt
    if current['Cached'] == 'true':
        prior = current['Prior']
        return dict(status=prior[4][1], reason=prior[4][2], required_work=prior[3][1])
    attempt = (current['Owner'], current['ContinuationSource'], tuple(current['RequiredWork']))
    if attempt == _requirements_attempt:
        return None
    _requirements_attempt = attempt
    result = host_requirements.assess_requirements(current['Provider'], request, current['RequiredWork'])
    return result if _publish_requirements(current, result, request) else None


def queue_response_preparation(provider, request, observations, destination, required_reads=None,
                               *, requirements=None, expected_owner=None, continuation_source=None):
    """Queue one trusted preparation for the next operation capture.

    Call after session/task admission. Observations must already have passed
    host outcome ingestion and belong to this task. This neither invokes the
    provider nor grants send permission. Latest explicit queue replaces earlier
    pending input; malformed input clears it rather than retaining stale work.
    Optional required_reads is the host's complete list of required read paths
    for this answer (1-16 unique paths). Every path must have successful evidence
    before queuing. Omitting it preserves preparation without asserting task
    answer readiness; the model never defines this requirement list.
    requirements='ConversationNoTools' requests the exact live host assessment
    for this input. It requires no observations and cannot accompany required_reads.
    expected_owner protects automatic admission-to-queue handoff.
    continuation_source is the host-retained completed-plan proof; the dispatcher
    rechecks it at queue, capture and publication. It is never model input.
    Capture suppresses an answer already accepted and consumed for the same
    task/input/evidence. Queuing alone never retries or sends a command.
    """
    from host_dispatch_config import destination_metadata
    from host_records import ConfigError, identifier, validate_send_text, encode
    global _pending_response
    _pending_response = None
    try:
        identifier(provider)
        (host_requirements.validate_request(request) if requirements is not None
         else validate_send_text(request))
        destination_metadata(destination)
        import janus
        current = janus.query_once(
            'hostRequirementsView(Context, Owner, Prior, Continuation, RequiredWork, Cached)')
        if not current.get('truth', False):
            return '(ResponseNoAction MissingSession)'
        if expected_owner is not None and current['Owner'] != expected_owner:
            return '(ResponseNoAction StaleInput)'
        if requirements is not None and current['RequiredWork']:
            return '(ResponseNoAction RequiresTools)'
        if requirements is not None and required_reads is not None:
            raise ConfigError('conflicting task requirements')
        contract = {'source': continuation_source or '', 'value': None}
        if continuation_source is not None:
            if requirements is not None or required_reads is None:
                raise ConfigError('continuation requires read evidence')
            proof = janus.query_once('mm_response_plan_contract(Owner, Source)',
                {'Owner': current['Owner'], 'Source': continuation_source})
            if not proof.get('truth', False):
                return '(ResponseNoAction StaleInput)'
        if requirements is not None:
            if requirements != 'ConversationNoTools':
                raise ConfigError('unsupported readiness contract')
            proof = janus.query_once('mm_response_conversation_source(Owner, Request, Requirements, Source)',
                                     {'Owner': current['Owner'], 'Request': encode(request)})
            if not proof.get('truth', False):
                return '(ResponseNoAction MissingConversationalRequirements)'
            contract = {'source': proof['Source'], 'value': proof['Requirements']}
        evidence = _response_evidence(request, current['Context'], observations, contract['value'])
        if required_reads is not None:
            if type(required_reads) is not list or not 1 <= len(required_reads) <= 16:
                raise ConfigError('expected 1-16 required read paths')
            for path in required_reads:
                identifier(path)
            if len(set(required_reads)) != len(required_reads):
                raise ConfigError('duplicate required read')
            if not set(required_reads) <= {row['path'] for row in evidence}:
                return '(ResponseNoAction MissingRequiredReads)'
        readiness = requirements or ('ReadEvidence' if required_reads is not None else '')
        if requirements is None and not _retain_read_requirement(current['Owner']):
            return '(ResponseNoAction StaleInput)'
        _pending_response = copy.deepcopy((provider, request, observations, destination,
                                           current['Owner'], contract, readiness,
                                           _answer_key(current['Owner'], request, evidence, destination)))
        return '(ResponsePreparationQueued)'
    except (ConfigError, ValueError, TypeError, RecursionError):
        return '(ResponseNoAction InvalidInput)'


# Example: capture ownership and requirements at the cleared host cycle boundary.
def _read_plan_context():
    import janus
    return janus.query_once(
        'hostReadPlanView(Context, Owner, Prior, Continuation, RequiredWork, Cached, Request, '
        'Snapshot, Epoch, Provider, Mode, ContextSource, PriorSource, ContinuationSource)')


# Example: one admitted two-file request reaches installation without a second user message.
def prepare_automatic_read_plan():
    import janus
    from uuid import uuid4
    from host_records import encode
    global _read_plan_attempt
    current = _read_plan_context()
    if not current.get('truth', False):
        return '(ContinuationSkipped NotEligible)'
    assessment = _refresh_requirements(current, current['Request'])
    if (assessment is None or assessment['status'] != 'RequiresTools'
            or assessment['required_work'] != ['Files']):
        return '(ContinuationSkipped NotReadTask)'
    # Requirements publication mutates the epoch; capture again before extraction.
    fresh = _read_plan_context()
    if not fresh.get('truth', False) or fresh['Owner'] != current['Owner']:
        return '(ContinuationRejected StaleInput)'
    if fresh['Mode'] == 'Sleep':
        return '(ContinuationSkipped AwaitingWake)'
    attempt = (fresh['Owner'], fresh['Request'])
    if attempt == _read_plan_attempt:
        return '(ContinuationSkipped AlreadyAttempted)'
    _read_plan_attempt = attempt
    proposal = host_requirements.extract_read_request(fresh['Provider'], fresh['Request'])
    steps = host_requirements.construct_read_steps(proposal)
    result = janus.query_once(
        'mm_install_read_plan(Owner,ContextSource,Snapshot,Epoch,IdSource,StepsSource,Text)',
        dict(Owner=fresh['Owner'], ContextSource=fresh['ContextSource'], Snapshot=fresh['Snapshot'],
             Epoch=fresh['Epoch'], IdSource=encode(str(uuid4())), StepsSource=steps))
    return result['Text'] if result.get('truth', False) else '(ContinuationRejected InvalidPlan)'


# Example: a finished plan queues its complete read evidence without selecting or sending.
def _queue_continuation_response(destination):
    import janus
    global _automatic_attempt
    current = janus.query_once(
        'mm_continuation_response_input(Owner, Proof, Request, Paths, Observations, Provider)')
    if not current.get('truth', False):
        return False
    attempt = ('continuation', current['Owner'], current['Proof'], json.dumps(destination, sort_keys=True))
    if attempt == _automatic_attempt:
        return True
    _automatic_attempt = attempt
    queue_response_preparation(current['Provider'], current['Request'], current['Observations'],
        destination, required_reads=current['Paths'], expected_owner=current['Owner'],
        continuation_source=current['Proof'])
    return True


# Example: an admitted explanation request queues once; idle capture does not retry.
def _queue_automatic_response():
    import janus
    from host_provisioning import response_destination
    global _automatic_attempt
    destination = response_destination()
    if destination is None or _pending_response is not None:
        return
    if _prepare_relation_question(destination):
        return
    if _queue_continuation_response(destination):
        return
    current = janus.query_once(
        'hostAutomaticResponseView(Context, Owner, Prior, Continuation, RequiredWork, Cached, '
        'Kind, Message, Summary, Provider, Epoch, Snapshot, PriorSource, ContinuationSource)')
    if not current.get('truth', False):
        return
    request = current['Message']
    if current['Kind'] == 'Replace':
        request = request.strip().partition(':')[2].strip()
    if current['Kind'] == 'FollowUp' or request != current['Summary']:
        request = current['Summary'] + '\n' + request
    result = _refresh_requirements(current, request)
    if result is None:
        return '(ResponseNoAction StaleInput)'
    if result['reason'] == 'Uncertain':
        return _prepare_requirement_clarification(current, request, destination)
    if result['status'] != 'Conversational':
        return '(ResponseNoAction ' + result['reason'] + ')'
    attempt = _answer_key(current['Owner'], request, [], destination)
    if attempt == _automatic_attempt:
        return
    _automatic_attempt = attempt
    return queue_response_preparation(current['Provider'], request, [], destination,
                                      requirements='ConversationNoTools', expected_owner=current['Owner'])


# Example: uncertain intent produces one bounded question through normal send admission.
def _prepare_requirement_clarification(current, request, destination):
    import janus
    global _automatic_attempt
    attempt = _answer_key(current['Owner'], request, [], destination)
    if attempt == _automatic_attempt:
        return
    _automatic_attempt = attempt
    proof = janus.query_once('mm_response_clarification_source(Owner, Source)',
                             {'Owner': current['Owner']})
    if not proof.get('truth', False):
        return
    text = 'Could you clarify what you want me to do? Please describe the task or give an example.'
    return _publish_question(current['Owner'], proof['Source'], text, destination,
                             'RequirementClarification', attempt)


RELATION_QUESTIONS = {
    'DuplicateOf': 'Is "{first}" the same task as "{second}"?',
    'ContinuationOf': 'Does "{first}" continue "{second}"?',
    'Supersedes': 'Does "{first}" replace "{second}"?',
}


# Example: relation_question('DuplicateOf', 'A', 'B') asks whether A and B are one task.
def relation_question(kind, first, second):
    question = RELATION_QUESTIONS[kind].format(first=first, second=second)
    return question + ' Reply "relation: yes" or "relation: no".'


# Example: an Unresolved relation check asks the user once through clarification.
def _prepare_relation_question(destination):
    import janus
    view = janus.query_once('hostRelationQuestionView(Owner, Contract, Type, First, Second)')
    if not view.get('truth', False) or view.get('Type') not in RELATION_QUESTIONS:
        return False
    text = relation_question(view['Type'], view['First'], view['Second'])
    key = _answer_key(view['Owner'], text, [], destination)
    return bool(_publish_question(view['Owner'], view['Contract'], text, destination,
                                  'RelationQuestion', key))


# Example: a fixed question is captured, then published only if the state is unchanged.
def _publish_question(owner, contract, text, destination, readiness, key):
    import janus
    from host_dispatch_config import binding
    from host_records import encode, record
    captured = janus.query_once(
        'mm_response_capture(Owner, Contract, Context, ContextSource, Snapshot, Epoch, Answered)',
        {'Owner': owner, 'Contract': contract})
    if not captured.get('truth', False):
        return None
    template = encode(binding({'skill': 'send', 'candidate': 'ask-clarification',
                               'arguments': ['placeholder']}, 'placeholder-frame', [], destination))
    result = janus.query_once(
        'mm_response_publish(Owner, Contract, ContextSource, Snapshot, Epoch, '
        'PreparedSource, Template, Readiness, AnswerKey)',
        {'Owner': owner, 'Contract': contract, 'Epoch': captured['Epoch'],
         'Snapshot': captured['Snapshot'], 'ContextSource': captured['ContextSource'],
         'PreparedSource': encode(record('ResponsePrepared', text)), 'Template': template,
         'Readiness': readiness, 'AnswerKey': key})
    return result if result.get('truth', False) else None


def _answer_key(owner, request, evidence, destination):
    # Content identity, not ticket/cycle identity or provider phrasing. Re-reading
    # unchanged content and reordering evidence must not evade suppression.
    if destination.get('channel') == 'irc':
        from host_dispatch_config import destination_metadata
        destination = dict(destination_metadata(destination)[1:])['egress'][0]
    payload = [owner, request, sorted({(row['path'], row['content']) for row in evidence}), destination]
    return hashlib.sha256(json.dumps(payload, sort_keys=True, ensure_ascii=True).encode()).hexdigest()


def _prepare_pending_response():
    """Run outside the lock; publish only if its captured host state is current."""
    global _pending_response
    pending, _pending_response = _pending_response, None
    if pending is None:
        return
    import janus
    from host_dispatch_config import binding
    from host_records import encode
    provider, request, observations, destination, owner, contract, readiness, answer_key = pending
    captured = janus.query_once(
        'mm_response_capture(Owner, Contract, Context, ContextSource, Snapshot, Epoch, Answered)',
        {'Owner': owner, 'Contract': contract['source']})
    if not captured.get('truth', False):
        return
    prepared = ('(ResponseNoAction AlreadyAnswered)' if captured['Answered'] == answer_key
                else prepare_response(provider, request, captured['Context'], observations,
                                      requirements=contract['value']))
    template = encode(binding({'skill': 'send', 'arguments': ['placeholder']},
                              'placeholder-frame', [], destination))
    janus.query_once(
        'mm_response_publish(Owner, Contract, ContextSource, Snapshot, Epoch, '
        'PreparedSource, Template, Readiness, AnswerKey)',
        {'Owner': owner, 'Contract': contract['source'], 'Epoch': captured['Epoch'],
         'Snapshot': captured['Snapshot'], 'ContextSource': captured['ContextSource'],
         'PreparedSource': prepared, 'Template': template, 'Readiness': readiness,
         'AnswerKey': answer_key})


def new_session():
    from uuid import uuid4
    return '"' + str(uuid4()) + '"'  # Preserve String type through PeTTa's Python bridge.


# Example: ./notes.txt resolves against Core's working directory, never by basename search.
def resolve_read_reference(reference):
    import os
    from host_records import ConfigError, encode, identifier
    try:
        identifier(reference)
        path = os.path.abspath(reference)
        identifier(path)
        path.encode('utf-8')
        return encode(path)
    except (ConfigError, ValueError, TypeError, OSError):
        return '""'


# Example: run queued provider work before MeTTa captures operations under the lock.
def prepare_pending_operations():
    """Queue and prepare replies outside the dispatch lock; publication rechecks state."""
    _queue_automatic_response()
    _prepare_pending_response()
    return 1


def incompatible_core():
    raise RuntimeError("OmegaClaw-Core requires the MeTTa loop dispatch hooks; refusing startup")
