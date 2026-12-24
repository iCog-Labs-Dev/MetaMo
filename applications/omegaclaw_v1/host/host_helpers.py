"""Host helpers MetaMo needs from any host, whether OmegaClaw-Core or Omega.

These used to live in the host's own helper module; Omega's has none of them.
"""
import json
import math
import os
import re

STATUS_QUESTIONS = (
    r"(?:what is|what's) (?:the |its )?(?:status|result|outcome)(?: of (?:the |my )?task)?",
    r"(?:is it|are you|is the task) (?:done|finished|complete)",
    r"(?:did it|did the task) (?:work|succeed|finish)",
    r"(?:what happened|any updates|how is it going)",
)


# Text from MeTTa, as valid UTF-8 str; undecodable bytes are dropped.
# Example: text(b"caf\xc3\xa9") -> "café"
def text(value) -> str:
    try:
        if isinstance(value, bytes):
            return value.decode("utf-8", errors="ignore")
        return str(value).encode("utf-8", errors="ignore").decode("utf-8", errors="ignore")
    except Exception:
        return str(value)


# Non-sensitive runtime context for the prompt, read at call time because the
# host may change its working directory while running.
# Example: runtime_context() -> '{"working_directory":"/w"}'
def runtime_context() -> str:
    return json.dumps({"working_directory": os.getcwd()}, ensure_ascii=False, separators=(",", ":"))


# Appends the latest command result as its own line. The same value may arrive
# twice in one loop iteration, so an identical trailing line is already merged;
# repeats separated by other results are kept.
# Example: merge_observed_execution_commands("a", "b") -> "a\nb"; ("a\nb", "b") -> "a\nb"
def merge_observed_execution_commands(existing, latest) -> str:
    previous = "" if existing is None else text(existing).strip()
    current = "" if latest is None else text(latest).strip()
    if not current:
        return previous
    if not previous:
        return current
    if previous == current or previous.endswith("\n" + current):
        return previous
    return previous + "\n" + current


# A 0/1 routing hint for narrow English status questions, never completion
# authority. Mixed requests and non-string input are not status questions.
# Example: is_result_status_question("Is it done?") -> 1; ("Read a.txt") -> 0
def is_result_status_question(message) -> int:
    if not isinstance(message, str) or len(message) > 1200:
        return 0
    question = " ".join(message.casefold().strip().rstrip("?.!").split())
    return int(any(re.fullmatch(pattern, question) for pattern in STATUS_QUESTIONS))


# JSON object hook that rejects duplicate keys.
# Example: json.loads('{"a":1,"a":2}', object_pairs_hook=unique_object) raises ValueError.
def unique_object(pairs) -> dict:
    result = {}
    for key, value in pairs:
        if key in result:
            raise ValueError("duplicate field")
        result[key] = value
    return result


# A finite int or float in [0, 1]; booleans are not scores.
# Example: unit_score(0.4) -> True; unit_score(True) -> False; unit_score(float('nan')) -> False
def unit_score(value) -> bool:
    return type(value) in (int, float) and math.isfinite(value) and 0 <= value <= 1


# Example: identifier("step-1") -> True; identifier("  ") -> False
def identifier(value) -> bool:
    return isinstance(value, str) and 0 < len(value) <= 256 and bool(value.strip())


# 1 when explicit host JSON progress shows Ready work left; anything else,
# prose included, is 0. Read-only: it neither runs work nor closes tasks.
#   task: {"task_id": str, "steps": [unique step IDs]}
#   observations: {"task_id": str, "completed_steps": [prefix of steps],
#                  "status": "Ready" | "Blocked" | "Unobserved" | "Failed"}
# Example: ('{"task_id":"t","steps":["a","b"]}',
#           '{"task_id":"t","completed_steps":["a"],"status":"Ready"}') -> 1
def task_needs_more_execution(task, observations) -> int:
    if not all(isinstance(value, str) and len(value) <= 1200 for value in (task, observations)):
        return 0
    try:
        plan = json.loads(task, object_pairs_hook=unique_object)
        progress = json.loads(observations, object_pairs_hook=unique_object)
        if not isinstance(plan, dict) or set(plan) != {"task_id", "steps"}:
            return 0
        if not isinstance(progress, dict) or set(progress) != {"task_id", "completed_steps", "status"}:
            return 0
        steps, completed = plan["steps"], progress["completed_steps"]
        if not identifier(plan["task_id"]) or progress["task_id"] != plan["task_id"]:
            return 0
        if not isinstance(steps, list) or not 1 <= len(steps) <= 16 or not all(map(identifier, steps)):
            return 0
        if len(set(steps)) != len(steps) or not isinstance(completed, list):
            return 0
        return int(progress["status"] == "Ready" and len(completed) < len(steps)
                   and completed == steps[:len(completed)])
    except (ValueError, TypeError, RecursionError):
        return 0
