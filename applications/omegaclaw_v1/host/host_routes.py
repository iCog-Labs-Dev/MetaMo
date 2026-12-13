"""IRC route access and channel destination checks.

Socket state lives in Core's channels/irc.py; these functions read it. They are
the only host code that Prolog's dispatch route guard calls through py_call.
"""
import sys


def irc_transport():
    # Startup owns loading the actual Core module; never import/start a channel
    # as a side effect of policy evaluation.
    module = sys.modules.get('irc')
    if module is None or not all(callable(getattr(module, name, None)) for name in
                                 ('route_snapshot', 'acquire_route', 'release_route')):
        raise RuntimeError('Core IRC routing guard is unavailable')
    return module


def irc_route_snapshot():
    """Bounded authoritative route for tickets and preparation CAS snapshots."""
    from host_dispatch_config import destination_metadata
    from host_records import ConfigError, encode, record, Symbol
    try:
        route = irc_transport().route_snapshot()
        metadata = dict(destination_metadata(dict(channel='irc', server=route['server'],
                            port=route['port'], recipient=route['recipient']))[1:])
        generation = route['generation']
        if type(generation) is not int or generation < 0 or type(route['connected']) is not bool:
            raise ConfigError('invalid transport state')
        return encode(record('IrcRoute', metadata['egress'][0], generation,
                             Symbol('Ready' if route['connected'] else 'Unavailable')))
    except (RuntimeError, ConfigError, KeyError, TypeError):
        return '(IrcRouteUnavailable)'


def acquire_irc_route():
    return irc_transport().acquire_route()


def release_irc_route():
    return irc_transport().release_route()


def send_observation_channel(destination):
    """Route recorded destination data; this does not validate send evidence."""
    if type(destination) is not str:
        return ''
    channel, separator, recipient = destination.partition(':')
    return channel if separator and recipient else ''


def supported_irc_destination(destination):
    """Validate canonical observation identity without consulting a live socket."""
    from host_dispatch_config import destination_metadata
    from host_records import ConfigError
    try:
        if type(destination) is not str:
            return 0
        channel, server, port, recipient = destination.split(':')
        if channel != 'irc':
            return 0
        metadata = dict(destination_metadata(dict(
            channel=channel, server=server, port=int(port), recipient=recipient))[1:])
        return int(metadata['egress'] == [destination])
    except (ConfigError, ValueError, TypeError):
        return 0
