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


# Read native identity as data; swrite preserves symbol/string distinctions.
_PREPARATION_CONTEXT = r"""
mm_response_context(Context,_Owner),
_Owner=[_Session,_Frame,_Commitment,_Task,_Input,_ResponseInput,_TransportInput], swrite(_Owner,Owner)
"""

# Follow-ups retain the same commitment's work; replacements have a different owner.
_REQUIREMENTS_CONTEXT = r"""
eval(['get-state','&host-task-requirements'], Prior),
eval(['get-state','&host-continuation'], Continuation),
(Prior=['HostTaskRequirements',[_Session,_Frame,_Commitment|_],_,['RequiredWork',Inherited],_,_]
 -> true ; Inherited=[]),
(_Commitment=['CommitmentSnapshot',_Id,_Frame,_Revision,'Open',_],
 Continuation=['HostContinuation',_Session,_Id,_Frame,_Revision|_]
 -> sort(['Files'|Inherited],RequiredWork) ; RequiredWork=Inherited),
(Prior=['HostTaskRequirements',_Owner,Continuation,['RequiredWork',RequiredWork],_,_]
 -> Cached=true ; Cached=false)
"""


# Example: successful read queuing preserves Files for later no-tool checks.
def _retain_read_requirement(owner):
    import janus
    result = janus.query_once('with_mutex(omegaclaw_dispatch, (' + _PREPARATION_CONTEXT + ',' +
        _REQUIREMENTS_CONTEXT + r''', sread(ExpectedOwner, _Expected), _Owner == _Expected,
        sort(['Files'|RequiredWork], _Work),
        _Value=['HostTaskRequirements',_Owner,Continuation,['RequiredWork',_Work],
                ['RequirementAssessment','RequiresTools','HostReadRequirement'],['AssessedRequest',""]],
        oc_dispatch_mutate(eval(['change-state!','&host-task-requirements',[quote,_Value]],_))
    ))''', {'ExpectedOwner': owner})
    return result.get('truth', False)


# Example: publication rejects a provider result after input, policy or route changes.
def _publish_requirements(current, result, request):
    import janus
    from host_records import encode, record, Symbol
    assessment = record('RequirementAssessment', Symbol(result['status']), Symbol(result['reason']))
    response = janus.query_once('with_mutex(omegaclaw_dispatch, (' + _PREPARATION_CONTEXT + ',' +
        _REQUIREMENTS_CONTEXT + r''', sread(ExpectedOwner, _Expected), _Owner == _Expected,
        oc_dispatch_epoch(Epoch), mm_dispatch_snapshot(_Snapshot),
        term_string(_ExpectedSnapshot, Snapshot), _Snapshot == _ExpectedSnapshot,
        sread(PriorSource, _ExpectedPrior), Prior == _ExpectedPrior,
        sread(ContinuationSource, _ExpectedContinuation), Continuation == _ExpectedContinuation,
        sread(WorkSource, _Work), sread(AssessmentSource, _Assessment),
        sread(RequestSource, _Request),
        _Value=['HostTaskRequirements',_Owner,Continuation,['RequiredWork',_Work],_Assessment,['AssessedRequest',_Request]],
        oc_dispatch_mutate(eval(['change-state!','&host-task-requirements',[quote,_Value]],_))
    ))''', dict(ExpectedOwner=current['Owner'], Epoch=current['Epoch'], Snapshot=current['Snapshot'],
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
        current = janus.query_once('with_mutex(omegaclaw_dispatch, (' + _PREPARATION_CONTEXT + ',' +
                                   _REQUIREMENTS_CONTEXT + '))')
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
    return janus.query_once('with_mutex(omegaclaw_dispatch, (' + _PREPARATION_CONTEXT + ',' +
        _REQUIREMENTS_CONTEXT + r""",
        mm_read_plan_context(_Owner,Context,Request,Snapshot,Epoch),
        eval([provider],Provider), eval([constitutionalMode],Mode), swrite(Context,ContextSource),
        swrite(Prior,PriorSource), swrite(Continuation,ContinuationSource)
    ))""")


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
    from host_dispatch_config import response_destination
    global _automatic_attempt
    destination = response_destination()
    if destination is None or _pending_response is not None:
        return
    if _queue_continuation_response(destination):
        return
    current = janus.query_once('with_mutex(omegaclaw_dispatch, (' + _PREPARATION_CONTEXT + ',' +
        _REQUIREMENTS_CONTEXT + r""",
        mm_dispatch_task_owner(_Commitment), mm_dispatch_owner(_Commitment),
        \+ mm_dispatch_busy,
        _ResponseInput=['HostResponseInput',_Frame,Kind,Message],
        memberchk(Kind,['NewTask','Replace','FollowUp']),
        _Commitment=['CommitmentSnapshot',_,_,_,'Open',Summary],
        eval([provider], Provider),
        oc_dispatch_epoch(Epoch), mm_dispatch_snapshot(_Snapshot), term_string(_Snapshot, Snapshot),
        swrite(Prior, PriorSource), swrite(Continuation, ContinuationSource)
    ))""")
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
    from host_dispatch_config import binding
    from host_records import encode, record
    global _automatic_attempt
    attempt = _answer_key(current['Owner'], request, [], destination)
    if attempt == _automatic_attempt:
        return
    _automatic_attempt = attempt
    proof = janus.query_once('mm_response_clarification_source(Owner, Source)',
                            {'Owner': current['Owner']})
    if not proof.get('truth', False):
        return
    captured = janus.query_once(
        'mm_response_capture(Owner, Contract, Context, ContextSource, Snapshot, Epoch, Answered)',
        {'Owner': current['Owner'], 'Contract': proof['Source']})
    if not captured.get('truth', False):
        return
    prepared = encode(record('ResponsePrepared',
        'Could you clarify what you want me to do? Please describe the task or give an example.'))
    template = encode(binding({'skill': 'send', 'candidate': 'ask-clarification',
                               'arguments': ['placeholder']}, 'placeholder-frame', [], destination))
    return janus.query_once(
        'mm_response_publish(Owner, Contract, ContextSource, Snapshot, Epoch, '
        'PreparedSource, Template, Readiness, AnswerKey)',
        {'Owner': current['Owner'], 'Contract': proof['Source'], 'Epoch': captured['Epoch'],
         'Snapshot': captured['Snapshot'], 'ContextSource': captured['ContextSource'],
         'PreparedSource': prepared, 'Template': template, 'Readiness': 'RequirementClarification',
         'AnswerKey': attempt})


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


# Locked access to the existing Prolog-backed host catalog. Internal variables
# stay private to Janus; only the serialized admission result crosses the boundary.
_READ_PLAN_ADMISSION = r'''
with_mutex(omegaclaw_dispatch, (
    catch((sread(PlanIdSource, _PlanId), sread(StepsSource, _Steps)), _, fail),
    eval([hostPrepareContinuation, [quote,_PlanId], [quote,_Steps]], _Prepared),
    (_Prepared = ['ContinuationPrepared',_PlanId,_Steps]
     -> (oc_dispatch_hooks(mm_dispatch_snapshot, mm_dispatch_resolve,
                           mm_dispatch_gate, mm_dispatch_execute),
         mm_dispatch_owner_current,
         commitmentSnapshot(['CommitmentSnapshot',_,_OwnerFrame,_,'Open',_]),
         eval(['get-state','&cfv2-current-frame-id'], _OwnerFrame),
         mm_dispatch_live_policies(_Global, _Frame, _Accounting),
         eval([frameStateForMetaMo], _Bundle), _Bundle=['FrameStateBundle'|_]
         -> findall(['HostCommandBinding',_Command,_Request,_Operation],
                    mm_dispatch_binding(_Command,_Request,_Operation), _Bindings),
            length(_Bindings, _Count),
            (_Count =< 128
             -> eval([continuationAdmitReads, [quote,_PlanId], [quote,_Steps],
                      [quote,_Bindings], [quote,_Bundle], [quote,_Global], [quote,_Frame]], _Result)
             ; _Result=['ContinuationRejected','InvalidCatalog'])
         ; _Result=['ContinuationRejected','MissingAdmissionContext'])
     ; _Result=['ContinuationRejected','InvalidPlan']),
    swrite(_Result, Text)
))
'''


# Example: admission checks all proposed reads without installing a continuation or ticket.
def admit_read_plan(plan_id, steps_source):
    """Trusted F3.3 bridge; serialized admission is advisory until installation.

    Relative references use the host cwd. No tilde/glob expansion or symlink
    following is performed; only an exact installed canonical binding can match.
    Future installation and dispatch must revalidate current policy/ownership.
    """
    import janus
    from host_records import ConfigError, encode, identifier
    try:
        identifier(plan_id)
        if type(steps_source) is not str or len(steps_source.encode('utf-8')) > 32768:
            return '(ContinuationRejected InvalidPlan)'
        # The existing Prolog-backed catalog requires this locked bridge. All
        # plan traversal and policy decisions remain in MeTTa, not Python code.
        result = janus.query_once(_READ_PLAN_ADMISSION,
                                  {'PlanIdSource': encode(plan_id), 'StepsSource': steps_source})
        return result['Text'] if result.get('truth', False) else '(ContinuationRejected InvalidPlan)'
    except (ConfigError, ValueError, TypeError, RecursionError):
        return '(ContinuationRejected InvalidPlan)'


# Example: admit only the still-recorded correction through the existing read gate.
def admit_correction(correction_source):
    """Point-in-time F4.4 admission; never edits the plan or issues a retry ticket."""
    import janus
    try:
        if type(correction_source) is not str or len(correction_source.encode('utf-8')) > 32768:
            return '(ContinuationRejected InvalidCorrection)'
    except (ValueError, TypeError):
        return '(ContinuationRejected InvalidCorrection)'
    # As with read-plan admission, the Prolog-backed catalog requires a locked
    # bridge. Correlation, step construction and gate decisions remain MeTTa.
    result = janus.query_once(r'''
with_mutex(omegaclaw_dispatch, (
    catch(sread(Source, _Correction), _, fail), ground(_Correction),
    eval([continuationAdmitCorrection, [quote,_Correction]], _Result),
    swrite(_Result, Text)
))
''', {'Source': correction_source})
    return result['Text'] if result.get('truth', False) else '(ContinuationRejected InvalidCorrection)'


# Example: a lost callback cannot hide Core's retained uncertainty from the next cycle.
def observe_pending_invocation():
    """Ingest only Core's exact unresolved result for the retained selected read."""
    import janus
    result = janus.query_once(r'''
with_mutex(omegaclaw_dispatch, (
    (eval(['get-state','&selected-operation-decision'], _Decision),
     _Decision=['OperationDecision',_,_,_Command,_Ticket],
     _Command=['read-file',_],
     oc_dispatch_result(_Ticket,_Command,_Result),
     _Result=['DispatchResult','Unobserved','ExecutionUncertain',none]
     -> eval([ingestOperationOutcome,[quote,['OperationOutcome',_Decision,
                 ['attempted-command',_Command],'Unobserved',_Result]]], _Outcome)
     ; _Outcome=['OutcomeSkipped','NoUncertainInvocation']),
    swrite(_Outcome, Text)
))
''')
    return result['Text'] if result.get('truth', False) else '(OutcomeSkipped NoUncertainInvocation)'


# Example: a trusted host resumes only a freshly revalidated F4.4 correction.
def resume_continuation(admission_source):
    """safe point; preserve completed evidence and invalidate old tickets once."""
    import janus
    try:
        if type(admission_source) is not str or len(admission_source.encode('utf-8')) > 32768:
            return '(ContinuationRejected InvalidAdmission)'
    except (ValueError, TypeError):
        return '(ContinuationRejected InvalidAdmission)'
    result = janus.query_once(r'''
with_mutex(omegaclaw_dispatch, (
    catch(sread(Source, _Admission), _, fail), ground(_Admission),
    (mm_dispatch_busy -> _Result=['ContinuationRejected','OutstandingInvocation']
     ; eval([continuationResumeAdmission, [quote,_Admission]], _Result)),
    (_Result=['ContinuationResumed',_,_,_] -> oc_dispatch_mutate(true) ; true),
    swrite(_Result, Text)
))
''', {'Source': admission_source})
    return result['Text'] if result.get('truth', False) else '(ContinuationRejected InvalidAdmission)'


# Example: cycle-zero and later installation share the same serialized guard.
def begin_continuation(plan_id, steps_source):
    """Trusted safe point used by the admitted-installation transaction."""
    import janus
    from host_records import ConfigError, encode, identifier
    try:
        identifier(plan_id)
        if type(steps_source) is not str or len(steps_source.encode('utf-8')) > 32768:
            return '(ContinuationRejected InvalidPlan)'
    except (ConfigError, ValueError, TypeError):
        return '(ContinuationRejected InvalidPlan)'
    result = janus.query_once(r'''
with_mutex(omegaclaw_dispatch, (
    catch((sread(IdSource, _Id), sread(StepsSource, _Steps)), _, fail),
    eval([hostPrepareContinuation, [quote,_Id], [quote,_Steps]], _Prepared),
    (_Prepared \= ['ContinuationPrepared',_Id,_Steps]
     -> _Result=['ContinuationRejected','InvalidPlan']
     ; mm_dispatch_busy
     -> _Result=['ContinuationRejected','OutstandingInvocation']
     ; eval([continuationStartInSession, [quote,_Id], [quote,_Steps]], _Result)),
    swrite(_Result, Text)
))
''', {'IdSource': encode(plan_id), 'StepsSource': steps_source})
    return result['Text'] if result.get('truth', False) else '(ContinuationRejected InvalidPlan)'


# The host lock spans nested F3.3/F3.4 calls. Their locks are reentrant on this
# serialized interpreter; no provider or handler is invoked during installation.
_INSTALL_ADMITTED_CONTINUATION = r'''
with_mutex(omegaclaw_dispatch, (
    catch((sread(ContextSource, _ExpectedContext), sread(CommitmentSource, _ExpectedOwner),
           sread(AdmissionSource, _Admission)), _, fail),
    (ground(_ExpectedContext-_ExpectedOwner-_Admission),
     _Admission=['ContinuationAdmitted',_Id,_Steps]
     -> (eval(['get-state','&operation-context'], _CurrentContext),
         commitmentSnapshot(_CurrentOwner),
         _CurrentContext == _ExpectedContext, _CurrentOwner == _ExpectedOwner
         -> eval([hostAdmitContinuation, [quote,_Id], [quote,_Steps]], _Rechecked),
            (_Rechecked=['ContinuationAdmitted',_Id,_Resolved]
             -> eval([hostBeginContinuation, [quote,_Id], [quote,_Resolved]], _Result),
                (_Result=['ContinuationStarted',_Id] -> oc_dispatch_mutate(true) ; true)
             ; _Result=_Rechecked)
         ; _Result=['ContinuationRejected','StaleOwnership'])
     ; _Result=['ContinuationRejected','InvalidAdmission']),
    swrite(_Result, Text)
))
'''


# Example: an old admission cannot install after task replacement or permission revocation.
def install_admitted_continuation(context_source, commitment_source, admission_source):
    """Install exact admitted steps for an expected host owner, with fresh policy checks.

    Capture context/commitment before proposal preparation. Rejection preserves
    the current plan and epoch; success invalidates prior tickets once. This
    trusted API does not extract requests, select work, or execute handlers.
    """
    import janus
    try:
        sources = (context_source, commitment_source, admission_source)
        if any(type(value) is not str or len(value.encode('utf-8')) > 32768 for value in sources):
            return '(ContinuationRejected InvalidAdmission)'
    except (ValueError, TypeError):
        return '(ContinuationRejected InvalidAdmission)'
    result = janus.query_once(_INSTALL_ADMITTED_CONTINUATION, {
        'ContextSource': context_source, 'CommitmentSource': commitment_source,
        'AdmissionSource': admission_source})
    return result['Text'] if result.get('truth', False) else '(ContinuationRejected InvalidAdmission)'


def capture():
    import janus
    _queue_automatic_response()
    _prepare_pending_response()
    result = janus.query_once("""
with_mutex(omegaclaw_dispatch, (
    eval(['get-state','&active-frame-bundle'], _Bundle),
    (oc_dispatch_hooks(mm_dispatch_snapshot, mm_dispatch_resolve,
                       mm_dispatch_gate, mm_dispatch_execute),
     eval([frameStateForMetaMo], _Current), _Current == _Bundle,
     \+ mm_dispatch_busy(['read-file',_]),
     mm_dispatch_live_policies(_Global, _Frame, _Accounting)
     -> findall([_Candidate,_Command,_Operation],
          mm_dispatch_resolve(
            ['AdmissionRequest','propose-candidate','current-frame',_Candidate],
            _Command, _Operation), _Bindings),
        length(_Bindings, _Count),
        (_Count =< 128
         -> findall(['HostOperation',_Candidate,_Command,_Operation,_Global,_Frame,_Ticket],
              (member([_Candidate,_Command,_Operation], _Bindings),
               mm_dispatch_operation_route(_Operation),
               coreDispatchCapture(
                 ['AdmissionRequest','propose-candidate','current-frame',_Candidate], _Ticket)),
              _Rows)
         ; _Rows=[])
     ; _Rows=[]),
    swrite(_Rows, Text)
))
""")
    if not result.get("truth", False):
        return "()"
    return result["Text"]


def incompatible_core():
    raise RuntimeError("OmegaClaw-Core requires the MeTTa loop dispatch hooks; refusing startup")
