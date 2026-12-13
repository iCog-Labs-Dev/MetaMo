"""Two explicit real Core file reads with normal production host bindings."""
import json
import host_dispatch_config as host
import host_provisioning as provisioning
import host_config_fixture as files
import host_requirements


# Route trusted text through the MeTTa ingress entry point, as the host does.
def _ingest(text):
    import janus
    result = janus.query_once('eval([hostIngestText, Text], _Result), swrite(_Result, Source)',
                              {'Text': text})
    return result['Source']


_config_path = None
_commands = None
_unreadable = None


# Example: exists_file still succeeds but the native reader throws when opening this fixture file.
def make_selected_read_unreadable():
    import os
    import stat
    import janus
    from pathlib import Path
    global _unreadable
    command = janus.query_once('eval([selectedHostCommand],Command)')['Command']
    assert command[0] == 'read-file', command
    path = Path(command[1])
    _unreadable = (path, stat.S_IMODE(path.stat().st_mode))
    path.chmod(0)
    assert path.exists() and not os.access(path, os.R_OK), 'fixture must run as an unprivileged user'
    return 1


# Example: restoring access is not evidence that an earlier uncertain invocation failed.
def restore_selected_read():
    global _unreadable
    if _unreadable is not None:
        path, mode = _unreadable
        path.chmod(mode)
        _unreadable = None
    return 1


# Example: even a reply echoing the actual uncertain owner/step cannot authorize a correction.
def uncertain_correction_message():
    import janus
    from pathlib import Path
    state = janus.query_once('''eval([hostContinuationRecovery],Recovery),
        eval(['get-state','&continuation-plan-revision'],Revision)''')
    recovery = state['Recovery']
    assert recovery[7][1] == 'Uncertainty', recovery
    data = dict(session=recovery[1], commitment=recovery[2], plan=recovery[5],
                step=recovery[6], revision=state['Revision'],
                path=str(Path(_commands[0][1]).with_name('unrequested.txt')))
    return 'correction: ' + json.dumps(data)


# Example: echo the host's exact target, changing one field to exercise stale replies.
def correction_message(field='', value=''):
    import janus
    target = janus.query_once('eval([hostCorrectionTarget], Target)')['Target']
    data = dict(zip(('session', 'commitment', 'plan', 'step', 'revision'), target[1:]))
    data['path'] = '(change-state! &error "must remain data")'
    if field:
        data[field] = int(value) if field == 'revision' else value
    return 'correction: ' + json.dumps(data)


# Example: compare all recovery/selection state and Core tickets before/after admission.
def correction_validation_state():
    import janus
    result = janus.query_once('''
        findall([_K,_V], (member(_K, ['&host-continuation','&continuation-evidence',
            '&continuation-recovery','&continuation-correction','&continuation-plan-revision','&continuation-retries',
            '&continuation-applied-decision','&continuation-clarification',
            '&task-continuation-view','&selected-operation-decision','&selected-host-operation',
            '&last-operation-outcome','&host-response-input','&error']), nb_current(_K,_V)), States),
        commitmentSnapshot(Owner), oc_dispatch_epoch(Epoch),
        findall([_T,_I,_E,_C],oc_dispatch_ticket(_T,_I,_E,_C),Tickets),
        findall([_T,_C,_R],oc_dispatch_result(_T,_C,_R),Results)
    ''')
    return repr(result)


# Example: the corrected reference resolves to the second configured read, even with quotes.
def correction_path(kind='absolute'):
    import os
    from pathlib import Path
    path = _commands[1][1]
    if kind == 'relative':
        path = os.path.relpath(path)
    elif kind == 'alias':
        path = str(Path(_commands[0][1]).with_name('alias.txt'))
    elif kind == 'unconfigured':
        path = str(Path(path).with_name('unconfigured.txt'))
    elif kind == 'quoted':
        path = _commands[0][1]
    elif kind == 'replacement':
        path = str(Path(path).with_name('unrequested.txt'))
    return host.encode(path)


# Example: remove only the selected fixture input to obtain a real missing-file outcome.
def remove_pending_file():
    import janus
    from pathlib import Path
    command = janus.query_once('eval([selectedHostCommand],Command)')['Command']
    assert command == _commands[1], command
    Path(command[1]).unlink()
    return 1


# Example: resume itself must neither allocate a ticket nor invoke a handler.
def resume_ledger():
    import janus
    return repr(janus.query_once('''
        findall([_T,_I,_E,_C],oc_dispatch_ticket(_T,_I,_E,_C),Tickets),
        findall([_T,_C,_R],oc_dispatch_result(_T,_C,_R),Results)
    '''))


# Example: the answer collector accepts the original first result and corrected second result.
def verify_resumed_evidence():
    import janus
    from pathlib import Path
    result = janus.query_once('''mm_response_context(_,Owner),
        mm_response_continuation(Owner,_,Paths,Observations,_),
        findall([_Command,_Result],oc_dispatch_result(_,_Command,_Result),Results)''')
    replacement = str(Path(_commands[1][1]).with_name('unrequested.txt'))
    assert result['truth'] and result['Paths'] == [_commands[0][1], replacement], result
    assert [row[4][3] for row in result['Observations']] == [
        'observed local file content', 'unrequested content'], result
    assert len([row for row in result['Results'] if row[0] == _commands[0]]) == 1, result
    return 1


# Example: ambiguity in the trusted catalog must reject correction admission too.
def duplicate_correction_binding(enabled):
    import janus
    query = ('''sread(Source, Command), oc_dispatch_mutate((
        mm_dispatch_binding(Command,Request,Operation),
        assertz(mm_dispatch_binding(Command,Request,Operation))))''' if enabled else
        '''sread(Source, Command), oc_dispatch_mutate((
        retract(mm_dispatch_binding(Command,Request,Operation)),
        retractall(mm_dispatch_binding(Command,_,_)),
        assertz(mm_dispatch_binding(Command,Request,Operation))))''')
    return int(janus.query_once(query, {'Source': command(1)})['truth'])


# Example: the real ingress callback correlates the missing second read without any effect.
def verify_correction_ingress():
    import janus
    before = janus.query_once('''eval([hostCorrectionTarget], Target),
        eval(['get-state','&host-continuation'],Plan),
        eval(['get-state','&continuation-evidence'],Evidence),
        eval(['get-state','&host-response-input'],Input),
        eval(['get-state','&host-transport-input'],Transport),
        commitmentSnapshot(Owner), oc_dispatch_epoch(Epoch),
        findall(_T,oc_dispatch_result(_T,_,_),Tickets)''')
    assert before['Target'][4] == '2', before
    assert len(before['Evidence'][5]) == 1, before
    message = correction_message()

    def route(body, sender='Nahom'):
        text = sender + ': ' + body if _auto_scenario == 'missing-irc' else body
        return janus.query_once('sread(Source,Message), eval([coreLoopIngest,[quote,Message]],Result)',
                                {'Source': host.encode(text)})['Result']

    if _auto_scenario == 'missing-irc':
        assert route(message, 'Other') == ['HostInput', 'Held', 'SenderMismatch']
    for field, value in (('session', 'old'), ('commitment', 'other'),
                         ('plan', 'old'), ('step', '1'), ('revision', '1')):
        assert route(correction_message(field, value)) == ['HostInput', 'Held', 'StaleCorrection']
    expected = ['HostInput', 'CorrectionRecorded', before['Target']]
    assert route(message) == expected
    assert route(message) == expected
    assert route(correction_message('path', 'different.txt')) == [
        'HostInput', 'Held', 'CorrectionAlreadyPending']
    after = janus.query_once('''eval(['get-state','&host-continuation'],Plan),
        eval(['get-state','&continuation-evidence'],Evidence),
        eval(['get-state','&host-response-input'],Input),
        eval(['get-state','&host-transport-input'],Transport),
        eval([hostContinuationCorrection],Correction),
        commitmentSnapshot(Owner), oc_dispatch_epoch(Epoch),
        findall(_T,oc_dispatch_result(_T,_,_),Tickets)''')
    for field in ('Plan', 'Evidence', 'Input', 'Transport', 'Owner', 'Epoch', 'Tickets'):
        assert after[field] == before[field], (field, before, after)
    assert after['Correction'][1] == before['Target'], after
    assert after['Correction'][3] == '(change-state! &error "must remain data")', after
    # F4.4 runs against real Core ingress after one successful read and one missing read.
    # An unconfigured command-like path stays inert and preserves the completed evidence.
    retained = correction_validation_state()
    admitted = janus.query_once('eval([hostContinuationCorrection],_Correction), '
                                'hostAdmitCorrection(_Correction,_Result), swrite(_Result,Text)')
    assert admitted['Text'] == '(ContinuationRejected UnsupportedOperation)', admitted
    assert correction_validation_state() == retained
    if _auto_scenario == 'missing-irc':
        assert route('cancel: no longer needed')[1] == 'Cancelled'
        assert route(message) == ['HostInput', 'Held', 'MissingCommitment']
        assert janus.query_once('eval([hostContinuationCorrection],Value)')['Value'] == 'NoContinuationCorrection'
    return 1


def setup():
    global _config_path, _commands
    files.setup()
    _config_path = files.write('ambiguous')
    data = host.read_config(_config_path)
    _commands = [host.record(row['skill'], *row['arguments'])
                 for row in data['commands'] if row['skill'] == 'read-file']
    return _config_path


def plan():
    return host.encode([host.record('ExecutionStep', str(i + 1), command)
                        for i, command in enumerate(_commands)])


# Example: existing configured reads traverse F3.2's production constructor in order.
def proposed_steps(count=2):
    paths = [_commands[i % len(_commands)][1] + (str(i) if count > 2 else '')
             for i in range(count)]
    proposal = host_requirements.read_request_result('Proposed', paths, 'ValidatedProposal')
    return host_requirements.construct_read_steps(proposal)


# Example: parsing a serialized command-like path must never evaluate its contents.
def inert_steps():
    proposal = host_requirements.read_request_result(
        'Proposed', ['(change-state! &error "ran")', 'a "quote" \\ naïve.txt'], 'ValidatedProposal')
    return host_requirements.construct_read_steps(proposal)


# Example: cwd-relative references resolve to the exact catalog command, retaining order.
def relative_steps():
    import os
    paths = [os.path.relpath(command[1]) for command in reversed(_commands)]
    proposal = host_requirements.read_request_result('Proposed', paths, 'ValidatedProposal')
    return host_requirements.construct_read_steps(proposal)


# Example: different spellings of the same file must not create duplicate reads.
def aliased_steps():
    from pathlib import Path
    path = Path(_commands[0][1])
    paths = [str(path), str(path.parent) + '/./' + path.name]
    return host_requirements.construct_read_steps(
        host_requirements.read_request_result('Proposed', paths, 'ValidatedProposal'))


# Example: an unconfigured symlink cannot borrow its target's catalog binding.
def symlink_steps():
    from pathlib import Path
    link = Path(_commands[0][1]).with_name('alias.txt')
    link.symlink_to(_commands[0][1])
    return host_requirements.construct_read_steps(
        host_requirements.read_request_result('Proposed', [str(link)], 'ValidatedProposal'))


# Example: each denial is installed through the real configuration API, then restored.
def admission_config(scope, variant):
    data = host.read_config(_config_path)
    if variant == 'permission':
        data[scope]['permissions'].remove('files.read:' + _commands[1][1])
    elif variant == 'skill':
        data[scope]['skills'].remove('read-file')
    elif variant == 'budget':
        data[scope]['budgets'][0]['available'] = 0
    elif variant == 'constraint':
        data[scope]['constraints'].append(['DenySkill', 'read-file'])
    elif variant == 'cost':
        data[scope]['constraints'].append(['MaxCost', 'commands', 'units', 0])
    elif variant == 'unsupported':
        data['commands'] = [row for row in data['commands'] if row['arguments'] != [_commands[1][1]]]
    else:
        raise ValueError('unknown admission variant')
    path = _config_path + '.admission.json'
    with open(path, 'w', encoding='utf-8') as stream:
        json.dump(data, stream)
    return path


def command(index):
    return host.encode(_commands[index])


def deny_second():
    data = host.read_config(_config_path)
    data['frame']['permissions'].remove('files.read:' + _commands[1][1])
    with open(_config_path, 'w', encoding='utf-8') as stream:
        json.dump(data, stream)
    return _config_path


# Example: an uncertain Core ledger entry still blocks installation after selection clears.
def uncertain_invocation(enabled):
    import janus
    if enabled:
        query = '''assertz(oc_dispatch_result(['DispatchTicket',"f34-uncertain"],
                   ['read-file',"fixture"],
                   ['DispatchResult','Unobserved','ExecutionUncertain',none]))'''
    else:
        query = 'retractall(oc_dispatch_result([\'DispatchTicket\',"f34-uncertain"],_,_))'
    return int(janus.query_once(query)['truth'])


# Example: an allowed but unrequested file must never displace a pending plan read.
def with_unrequested_read():
    from pathlib import Path
    data = host.read_config(_config_path)
    extra = Path(_config_path).with_name('unrequested.txt')
    extra.write_text('unrequested content', encoding='utf-8')
    data['allowed_files'].append(str(extra))
    data['commands'].insert(0, {'skill': 'read-file', 'arguments': [str(extra)]})
    for scope in ('global', 'frame'):
        data[scope]['permissions'].append('files.read:' + str(extra))
    path = _config_path + '.unrequested.json'
    Path(path).write_text(json.dumps(data), encoding='utf-8')
    return path


_response_calls = 0
_response_mode = 'answer'


# Example: configure a local answer destination, retaining the real read catalog.
def enable_answers(mode='answer'):
    import lib_llm_ext
    global _response_mode
    _response_mode = mode
    data = host.read_config(_config_path)
    data['destination'] = {'channel': 'local', 'recipient': 'stdout'}
    data['completion_criterion'] = 'LocalAccepted'
    for scope in ('global', 'frame'):
        data[scope]['skills'].append('send')
        data[scope]['permissions'].extend(['channels.send', 'channels.send:local:stdout'])
        data[scope]['egress'] = ['local:stdout']
    if mode == 'denied':
        data['frame']['egress'] = []
    path = _config_path + '.answers.json'
    from pathlib import Path
    Path(path).write_text(json.dumps(data), encoding='utf-8')
    provisioning.configure_startup(path)
    provisioning.provision_startup()
    lib_llm_ext.PROMPT_DELIMITER = ':-:-:-:'
    lib_llm_ext.callProvider = answer_provider
    return 1


# Example: verify both actual observations reached preparation; never synthesize read evidence.
def answer_provider(provider, prompt, max_tokens):
    global _response_calls
    _response_calls += 1
    assert provider == 'Offline' and max_tokens == 16384
    payload = json.loads(prompt.split(':-:-:-:', 1)[1])
    assert payload['observations'] == [
        {'path': _commands[1][1], 'content': 'other content'},
        {'path': _commands[0][1], 'content': 'changed after invocation'}]
    if _response_mode == 'no-action':
        return '{"no_action":true}'
    if _response_mode == 'stale':
        import janus
        janus.query_once("oc_dispatch_mutate(eval(['change-state!','&host-response-input',"
                         "['HostResponseInput',\"configured-frame\",'FollowUp',\"new question\"]],_))")
    return '{"text":"Both files: other content; changed after invocation."}'


# Example: idle cycles and incomplete evidence never invoke preparation again.
def response_calls():
    return _response_calls


# Example: one allowed prefix cannot authorize a plan containing an unconfigured file.
def unallowed_steps():
    paths = [_commands[0][1], _commands[1][1] + '.unallowed']
    return host_requirements.construct_read_steps(
        host_requirements.read_request_result('Proposed', paths, 'ValidatedProposal'))


# Example: rejected admission/installation must not create any Core invocation result.
def dispatch_result_count():
    import janus
    return janus.query_once('aggregate_all(count, oc_dispatch_result(_,_,_), Count)')['Count']


_auto_calls = None
_auto_messages = None
_auto_scenario = None
_auto_before = None
_auto_question_turns = 0
_auto_correction = None
_auto_uncertain_messages = 0


# Example: only input/provider services are doubled; normal startup owns task and plan installation.
def install_auto_loop(scenario):
    import os
    import janus
    import local_channel
    import lib_llm_ext
    from pathlib import Path
    global _auto_calls, _auto_messages, _auto_scenario, _auto_before, _auto_question_turns
    global _auto_correction
    global _auto_uncertain_messages
    setup()
    data = host.read_config(with_unrequested_read())
    # Core's text ingress escapes quotes; use ordinary literal paths for this loop scenario.
    old_path = _commands[0][1]
    new_path = str(Path(old_path).with_name('first.txt'))
    Path(new_path).write_text('observed local file content', encoding='utf-8')
    data['allowed_files'] = [new_path if path == old_path else path for path in data['allowed_files']]
    for command in data['commands']:
        if command['arguments'] == [old_path]:
            command['arguments'] = [new_path]
    for scope in ('global', 'frame'):
        data[scope]['permissions'] = [item.replace(old_path, new_path) for item in data[scope]['permissions']]
    _commands[0] = host.record('read-file', new_path)
    data['frame_id'] = 'current-frame'
    data['destination'] = {'channel': 'local', 'recipient': 'stdout'}
    data['completion_criterion'] = 'LocalAccepted'
    for scope in ('global', 'frame'):
        data[scope]['skills'].append('send')
        data[scope]['permissions'].extend(['channels.send', 'channels.send:local:stdout'])
        data[scope]['egress'] = ['local:stdout']
    if scenario.startswith('missing'):
        data['commands'].append({'skill': 'send', 'candidate': 'ask-clarification',
            'arguments': ['Which allowed file should replace the unavailable file?']})
        if scenario == 'missing-denied':
            data['frame']['egress'] = []
        if scenario == 'missing-unbound':
            data['commands'] = [row for row in data['commands']
                                if row.get('candidate') != 'ask-clarification']
        if scenario == 'missing-ambiguous':
            data['commands'].append({'skill': 'send', 'candidate': 'ask-clarification',
                                    'arguments': ['A different question?']})
    if scenario == 'missing-resume-denied':
        replacement = str(Path(new_path).with_name('unrequested.txt'))
        data['frame']['permissions'].remove('files.read:' + replacement)
    if scenario in ('missing-irc', 'missing-resume-irc'):
        import irc
        import irc_routing_fixture
        irc_routing_fixture.connect()
        data['destination'] = dict(channel='irc', server='irc.example.org', port=6667, recipient='#room')
        data['completion_criterion'] = 'TransportSubmission'
        for scope in ('global', 'frame'):
            data[scope]['permissions'] = [item.replace('local:stdout', 'irc:irc.example.org:6667:#room')
                                           for item in data[scope]['permissions']]
            data[scope]['egress'] = ['irc:irc.example.org:6667:#room']
        irc.getLastMessage = auto_receive
    path = _config_path + '.loop.json'
    Path(path).write_text(json.dumps(data), encoding='utf-8')
    os.environ['OMEGACLAW_HOST_CONFIG'] = path
    _auto_scenario = scenario
    _auto_question_turns = 0
    _auto_uncertain_messages = 0
    _auto_correction = dict(sent=False, replay=False, retry=False) if scenario.startswith('missing-resume') else None
    if scenario == 'missing-resume-irc':
        _auto_correction['irc_writes'] = irc_routing_fixture.writes()
    _auto_calls = dict(classification=0, extraction=0, answer=0, messages=0)
    paths = auto_paths()
    _auto_messages = iter(('Compare ' + ' and '.join(paths),))
    if scenario in ('missing-irc', 'missing-resume-irc'):
        _auto_messages = iter(('Nahom: Compare ' + ' and '.join(paths),))
    _auto_before = janus.query_once('findall(_T,oc_dispatch_result(_T,_,_),Tickets)')['Tickets']
    local_channel.getLastMessage = auto_receive
    lib_llm_ext.PROMPT_DELIMITER = ':-:-:-:'
    lib_llm_ext.callProvider = auto_provider
    return 1


# Example: a denied reference is literal in the request, but absent from the trusted catalog.
def auto_paths():
    paths = [row[1] for row in reversed(_commands)]
    if _auto_scenario == 'unallowed':
        paths[1] += '.unallowed'
    return paths


# Example: only one polling turn supplies input; idle turns cannot supply the next read.
def auto_receive():
    message = next(_auto_messages, '')
    if not message and _auto_correction is not None:
        message = auto_correction_message()
    if not message and _auto_scenario == 'uncertain-read':
        message = auto_uncertain_message()
    _auto_calls['messages'] += int(bool(message))
    return message


# Example: correction and follow-up text cannot resolve an observed uncertain read.
def auto_uncertain_message():
    import janus
    global _auto_uncertain_messages
    state = janus.query_once('''eval([hostContinuationRecovery],Recovery),
        eval(['get-state','&continuation-plan-revision'],Revision)''')
    recovery = state['Recovery']
    if not isinstance(recovery, list) or recovery[7][1] != 'Uncertainty' or _auto_uncertain_messages >= 2:
        return ''
    _auto_uncertain_messages += 1
    restore_selected_read()
    if _auto_uncertain_messages == 2:
        return 'follow-up: the file is fixed, retry now'
    return uncertain_correction_message()


# Example: supply a real correction only after the actual question has been observed.
def auto_correction_message():
    import janus
    from pathlib import Path
    if _auto_correction['sent']:
        if _auto_correction['replay']:
            return ''
        _auto_correction['replay'] = True
        return _auto_correction['message'].replace('correction:', 'CORRECTION:', 1)
    state = janus.query_once('''
        eval(['get-state','&continuation-clarification'],Question),
        eval(['get-state','&continuation-evidence'],Evidence),
        eval([hostCorrectionTarget],Target)
    ''')
    if not isinstance(state['Question'], list) or state['Question'][2] != 'Delivered':
        return ''
    replacement = str(Path(_commands[0][1]).with_name('unrequested.txt'))
    if _auto_scenario == 'missing-resume-same':
        replacement = _commands[0][1]
        Path(replacement).write_text('unrequested content', encoding='utf-8')
    _auto_correction.update(state, sent=True, path=replacement)
    _auto_correction.update(janus.query_once('''
        eval([hostContinuationRecovery],_Recovery), _Recovery=['HeldReadRecovery',_,_,_,_,_,_,_,_Outcome],
        _Outcome=['OperationOutcome',_Decision,_,_,_Result], _Decision=['OperationDecision',_,_,_,_Failed],
        oc_dispatch_ticket(_Failed,_Intent,_Epoch,_Context),
        swrite([_Failed,_Intent,_Epoch,_Context,_Result],FailedSource), swrite(_Failed,FailedTicket),
        oc_dispatch_epoch(_Current),
        once((oc_dispatch_ticket(_Unused,_,_Current,_), \+ oc_dispatch_result(_Unused,_,_))),
        swrite(_Unused,UnusedTicket)
    '''))
    message = correction_message('path', replacement)
    if _auto_scenario == 'missing-resume-stale':
        message = correction_message('revision', '1')
    if _auto_scenario == 'missing-resume-irc':
        message = 'Nahom: ' + message
    _auto_correction['message'] = message
    return message


# Example: the corrected read gets a new ordinary ticket; prior tickets keep their identities/results.
def verify_retry_selection(result):
    import janus
    if _auto_correction is None or not _auto_correction['sent']:
        return
    if result['Command'] != ['read-file', _auto_correction['path']]:
        return
    assert not _auto_correction['retry'], result
    _auto_correction['retry'] = True
    selected = janus.query_once('''eval([selectedHostTicket],Ticket),
        eval(['get-state','&continuation-plan-revision'],Revision),
        eval(['get-state','&continuation-evidence'],Evidence), swrite(Ticket,Source)''')
    assert selected['Source'] != _auto_correction['FailedTicket'] and selected['Revision'] == 1, selected
    assert selected['Evidence'][5] == _auto_correction['Evidence'][5], selected
    checked = janus.query_once('''
        sread(Failed, _Failed), sread(Unused, _Unused), sread(Command, _Command),
        coreDispatchCommand(_Unused,_Command,Stale),
        eval([coreLoopDispatchCommand,[quote,_Failed],[quote,_Command]],Substitution),
        oc_dispatch_ticket(_Failed,_Intent,_Epoch,_Context), oc_dispatch_result(_Failed,_OldCommand,_Result),
        coreDispatchCommand(_Failed,_OldCommand,Replay),
        swrite([_Failed,_Intent,_Epoch,_Context,_Result],FailedSource)
    ''', dict(Failed=_auto_correction['FailedTicket'], Unused=_auto_correction['UnusedTicket'],
              Command=result['Source']))
    assert checked['Stale'] == ['DispatchResult','Blocked','StaleSnapshot','none'], checked
    assert checked['Substitution'] == ['DispatchResult','Blocked','UnselectedOperation','none'], checked
    assert checked['Replay'] == ['DispatchResult','Executed','Feasible',['Error','read-file','FileUnavailable']], checked
    assert checked['FailedSource'] == _auto_correction['FailedSource'], checked


# Example: the model proposes references and answers from observations, never echoes commands.
def auto_provider(provider, prompt, max_tokens, *args):
    import janus
    global _auto_question_turns
    assert provider == 'Offline'
    if max_tokens == 512:
        _auto_calls['classification'] += 1
        return '{"kind":"External","needs":["Files"]}'
    if max_tokens == 4096:
        _auto_calls['extraction'] += 1
        if _auto_scenario == 'no-action':
            return '{"no_action":true}'
        if _auto_scenario == 'stale':
            janus.query_once("oc_dispatch_mutate(true)")
        if _auto_scenario == 'session':
            janus.query_once('eval([initOperationSession],_)')
        if _auto_scenario == 'cancel':
            assert 'Cancelled' in _ingest('cancel: stop during extraction')
        return json.dumps({'files': auto_paths()})
    if max_tokens == 16384:
        _auto_calls['answer'] += 1
        payload = json.loads(prompt.split(':-:-:-:', 1)[1])
        second = ({'path': _auto_correction['path'], 'content': 'unrequested content'}
                  if _auto_correction is not None else
                  {'path': _commands[0][1], 'content': 'observed local file content'})
        assert payload['observations'] == [
            {'path': _commands[1][1], 'content': 'other content'},
            second]
        if _auto_correction is not None:
            return '{"text":"Both files were inspected: other content; unrequested content."}'
        return '{"text":"Both files were inspected: other content; observed local file content."}'
    raise AssertionError('Host command execution must not require a model echo')


# Example: failure/revocation injection happens after host selection, before dispatch.
def auto_before_dispatch():
    import janus
    global _auto_question_turns
    result = janus.query_once('eval([selectedHostCommand],Command), swrite(Command,Source)')
    if _auto_scenario == 'uncertain-read' and result['Command'] == _commands[0]:
        make_selected_read_unreadable()
    verify_retry_selection(result)
    if _auto_scenario.startswith('missing'):
        if result['Command'] == _commands[0] and (_auto_correction is None or not _auto_correction['sent']):
            from pathlib import Path
            Path(_commands[0][1]).unlink()
        if result['Command'] and result['Command'][0] == 'send':
            _auto_question_turns += 1
            if _auto_scenario == 'missing-no-action' and _auto_question_turns == 1:
                return 0
            if _auto_scenario == 'missing-stale':
                janus.query_once('oc_dispatch_mutate(true)')
            if _auto_scenario == 'missing-uncertain':
                # Trusted callback fixture only: no handler success is claimed for this attempt.
                outcome = janus.query_once("""eval(['get-state','&selected-operation-decision'],Decision),
                    sread(CommandSource,Command),
                    Outcome=['OperationOutcome',Decision,['attempted-command',Command],
                             'Unobserved',['DispatchResult','Unobserved','ExecutionUncertain',none]],
                    eval([ingestOperationOutcome,[quote,Outcome]],Result)""",
                    {'CommandSource': result['Source']})
                assert outcome['Result'] == 'OutcomeAccepted', outcome
                return 0
    return 1


# Example: verify real Core invocations after a single input, not helper-installed plan state.
def verify_auto_loop():
    import janus
    records = janus.query_once('findall([_T,_C,_R],oc_dispatch_result(_T,_C,_R),Rows)')['Rows']
    fresh = [row for row in records if row[0] not in _auto_before]
    if _auto_scenario == 'uncertain-read':
        return verify_uncertain_loop(fresh)
    if _auto_correction is not None:
        return verify_automatic_resume(fresh)
    assert _auto_calls == dict(classification=1, extraction=1,
                              answer=int(_auto_scenario in ('answer', 'sleep')), messages=1), _auto_calls
    state = janus.query_once("commitmentSnapshot(Owner), eval(['get-state','&host-continuation'],Plan)")
    if _auto_scenario.startswith('missing'):
        return verify_missing_loop(fresh, state)
    if _auto_scenario not in ('answer', 'sleep'):
        assert not [row for row in fresh if row[1][0] in ('read-file', 'send')], fresh
        assert state['Plan'] == [], state
        assert state['Owner'][4] == ('Abandoned' if _auto_scenario == 'cancel' else 'Open'), state
        return 1
    reads = [row for row in fresh if row[1][0] == 'read-file']
    assert [row[1][1] for row in reads] == auto_paths(), reads
    assert all(row[2][1:3] == ['Executed', 'Feasible'] for row in reads), reads
    sends = [row for row in fresh if row[1][0] == 'send']
    assert len(sends) == 1 and sends[0][2] == [
        'DispatchResult', 'Executed', 'Feasible', ['SendObservation', 'local:stdout', 'Accepted']], sends
    assert state['Owner'][4] == 'Completed', state
    return 1


# Example: native uncertainty survives corrected input and idle cycles without any retry or answer.
def verify_uncertain_loop(records):
    import janus
    state = janus.query_once('''commitmentSnapshot(Owner),
        eval([hostContinuationRecovery],Recovery), eval([hostCorrectionTarget],Target),
        eval(['get-state','&continuation-evidence'],Evidence),
        eval(['get-state','&continuation-retries'],Retries),
        eval(['get-state','&continuation-plan-revision'],Revision),
        eval(['get-state','&continuation-correction'],Correction),
        eval([selectedHostCommand],Selected)''')
    reads = [row for row in records if row[1][0] == 'read-file']
    assert [row[1][1] for row in reads] == auto_paths(), reads
    assert reads[0][2] == ['DispatchResult','Executed','Feasible','other content'], reads
    assert reads[1][2] == ['DispatchResult','Unobserved','ExecutionUncertain','none'], reads
    assert not [row for row in records if row[1][0] == 'send'], records
    assert state['Recovery'][7] == ['ReadRecoveryNeed','Uncertainty','ExecutionUncertain'], state
    assert state['Recovery'][8][1][4] == reads[1][0], state
    assert state['Target'] == 'NoCorrectionTarget' and state['Correction'] == 'NoContinuationCorrection', state
    assert state['Owner'][4] == 'Open' and state['Selected'] == [] and state['Revision'] == 0, state
    assert len(state['Evidence'][5]) == 1, state
    assert state['Retries'][5] == [['StepRetries','1',0],['StepRetries','2',0]], state
    assert _auto_calls == dict(classification=1, extraction=1, answer=0, messages=3), _auto_calls
    return 1


# Example: actual polling routes correction ingress, resumes, captures and executes without host API calls.
def verify_automatic_resume(records):
    import janus
    state = janus.query_once('''commitmentSnapshot(Owner),
        eval(['get-state','&host-continuation'],Plan),
        eval(['get-state','&continuation-evidence'],Evidence),
        eval(['get-state','&continuation-plan-revision'],Revision),
        eval(['get-state','&continuation-correction'],Correction),
        eval(['get-state','&cfv2-current-frame-id'],CurrentFrame),
        eval(['get-state','&last-host-input'],Input), eval(['get-state','&prevmsg'],Raw)''')
    success = _auto_scenario in ('missing-resume', 'missing-resume-same', 'missing-resume-irc')
    assert _auto_calls == dict(classification=1, extraction=1, answer=int(success), messages=3), (_auto_calls, state)
    assert _auto_correction['sent'] and _auto_correction['replay'], _auto_correction
    reads = [row for row in records if row[1][0] == 'read-file' and row[2][1] == 'Executed']
    expected = auto_paths() + ([_auto_correction['path']] if success else [])
    assert [row[1][1] for row in reads] == expected, reads
    assert reads[0][2][3] == 'other content', reads
    assert reads[1][2][3] == ['Error','read-file','FileUnavailable'], reads
    assert _auto_correction['retry'] == success and state['Revision'] == int(success), state
    assert state['Evidence'][5][-1] == _auto_correction['Evidence'][5][0], state
    sends = [row for row in records if row[1][0] == 'send' and row[2][1] == 'Executed']
    assert len(sends) == (2 if success else 1), sends
    if not success:
        assert state['Plan'][6] == 'Held' and state['Owner'][4] == 'Open', state
        assert state['Evidence'] == _auto_correction['Evidence'], state
        return 1
    assert reads[2][2][3] == 'unrequested content', reads
    assert len({repr(row[0]) for row in reads}) == 3, reads
    assert len(state['Evidence'][5]) == 2, state
    assert state['Correction'] == 'NoContinuationCorrection', state
    if _auto_scenario == 'missing-resume-irc':
        import irc_routing_fixture
        assert irc_routing_fixture.writes() - _auto_correction['irc_writes'] == 2, state
        assert state['Owner'][4] == 'Open', state
        assert state['Plan'][6] == 'AwaitingCompletion', state
    else:
        assert state['Owner'][4] == 'Completed' and state['CurrentFrame'] == [], state
    return 1


# Example: actual Core polling asks once and leaves the missing second read held and open.
def verify_missing_loop(records, state):
    import janus
    reads = [row for row in records if row[1][0] == 'read-file']
    assert [row[1][1] for row in reads] == auto_paths(), reads
    assert reads[0][2] == ['DispatchResult', 'Executed', 'Feasible', 'other content'], reads
    assert reads[1][2] == ['DispatchResult', 'Executed', 'Feasible',
                           ['Error', 'read-file', 'FileUnavailable']], reads
    assert state['Owner'][4] == 'Open' and state['Plan'][6] == 'Held', state
    assert state['Plan'][7] == [['ExecutionStep', '2', _commands[0]]], state
    retained = janus.query_once("""eval([hostContinuationRecovery],Recovery),
        eval(['get-state','&continuation-evidence'],Evidence),
        eval(['get-state','&continuation-clarification'],Question),
        eval(['get-state','&recovery-view'],RecoveryView)""")
    assert retained['Recovery'][7] == ['ReadRecoveryNeed', 'MissingInput', 'FileUnavailable'], retained
    assert len(retained['Evidence'][5]) == 1, retained
    assert retained['RecoveryView'] == 'RecoveryPending', retained
    sends = [row for row in records if row[1][0] == 'send']
    if _auto_scenario in ('missing-denied', 'missing-unbound', 'missing-ambiguous'):
        assert not sends and retained['Question'] == 'NoClarificationObservation', retained
        return 1
    assert len(sends) == (0 if _auto_scenario == 'missing-uncertain' else 1), sends
    question = retained['Question']
    assert question[:2] == ['ClarificationObservation', retained['Recovery']], question
    expected_status = 'Held' if _auto_scenario in ('missing-stale', 'missing-uncertain') else 'Delivered'
    assert question[2] == expected_status, question
    assert question[3][1][2] == 'ask-clarification', question
    expected_outcome = ('Unobserved' if _auto_scenario == 'missing-uncertain'
                        else 'Blocked' if _auto_scenario == 'missing-stale' else 'Success')
    assert question[3][3] == expected_outcome, question
    assert _auto_question_turns == (2 if _auto_scenario == 'missing-no-action' else 1)
    if _auto_scenario == 'missing-irc':
        import irc_routing_fixture
        assert irc_routing_fixture.writes() == 1
        assert sends[0][2][3] == ['SendObservation', 'irc:irc.example.org:6667:#room',
                                  ['TransportSubmission', 'Submitted', 'Complete', 1, 1]], sends
    elif expected_status == 'Delivered':
        assert sends[0][2] == ['DispatchResult', 'Executed', 'Feasible',
                              ['SendObservation', 'local:stdout', 'Accepted']], sends
    return 1
