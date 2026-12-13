"""Host Python stays Python: no Prolog source, and each Janus call names one predicate."""
import ast
from pathlib import Path
import re
import unittest

HOST = Path(__file__).resolve().parents[1] / 'host'
JANUS_CALLS = {'query_once', 'apply_once', 'query', 'consult'}
# One predicate applied to variables only, e.g. 'hostTaskOwnerState(State, Source)'.
SINGLE_PREDICATE = re.compile(r'[a-z][A-Za-z0-9_]*(\(\s*[A-Z][A-Za-z0-9_]*(\s*,\s*[A-Z][A-Za-z0-9_]*)*\s*\))?')
PROLOG_MARKERS = (':-', 'with_mutex(', 'eval([', 'findall(', 'retractall(', 'assertz(', 'sread(')


def janus_calls(tree):
    """Yield each janus.<call>(...) node in a module."""
    for node in ast.walk(tree):
        if (isinstance(node, ast.Call) and isinstance(node.func, ast.Attribute)
                and node.func.attr in JANUS_CALLS
                and isinstance(node.func.value, ast.Name) and node.func.value.id == 'janus'):
            yield node


def string_constants(tree):
    """Yield every string literal in a module except docstrings."""
    docstrings = set()
    for node in ast.walk(tree):
        if isinstance(node, (ast.Module, ast.FunctionDef, ast.ClassDef)):
            body = getattr(node, 'body', [])
            if body and isinstance(body[0], ast.Expr) and isinstance(body[0].value, ast.Constant):
                docstrings.add(id(body[0].value))
    for node in ast.walk(tree):
        if isinstance(node, ast.Constant) and isinstance(node.value, str) and id(node) not in docstrings:
            yield node


class HostBoundaryTests(unittest.TestCase):
    def test_host_python_contains_no_prolog_source(self):
        for path in sorted(HOST.glob('*.py')):
            tree = ast.parse(path.read_text())
            for node in string_constants(tree):
                for marker in PROLOG_MARKERS:
                    with self.subTest(file=path.name, line=node.lineno):
                        self.assertNotIn(marker, node.value)

    def test_each_janus_call_names_one_predicate(self):
        for path in sorted(HOST.glob('*.py')):
            tree = ast.parse(path.read_text())
            for call in janus_calls(tree):
                with self.subTest(file=path.name, line=call.lineno):
                    query = call.args[0] if call.args else None
                    self.assertIsInstance(query, ast.Constant, 'query must be a literal')
                    self.assertTrue(SINGLE_PREDICATE.fullmatch(query.value), query.value)

    def test_report_remaining_crossings(self):
        janus = {path.name: sum(1 for _ in janus_calls(ast.parse(path.read_text())))
                 for path in sorted(HOST.glob('*.py'))}
        py_calls = {path.name: path.read_text().count('py_call(')
                    for path in sorted(HOST.glob('*.pl'))}
        print('\nJanus calls:', {name: n for name, n in janus.items() if n})
        print('py_call in Prolog:', {name: n for name, n in py_calls.items() if n})
        self.assertGreaterEqual(sum(janus.values()), 0)


if __name__ == '__main__':
    unittest.main()
