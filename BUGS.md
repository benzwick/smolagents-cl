# smolagents-cl Bug Tracker

This document tracks known bugs and issues in the Common Lisp port.
For Python-original bugs, see the GitHub issues on the main repository.

## Open Bugs

### BUG-001: CodeAgent step-agent is a stub
- **Status**: Open
- **Severity**: High
- **Module**: `agents.lisp`
- **Description**: The `step-agent` method for `code-agent` is a placeholder
  that doesn't actually execute code. It just records the model output as an
  observation. Full code execution support is needed.
- **Workaround**: Use `tool-calling-agent` instead.
- **Related**: Phase 3 in ROADMAP.md

### BUG-002: Monitor update-metrics uses funcall with symbols
- **Status**: Open
- **Severity**: Medium
- **Module**: `monitoring.lisp`
- **Description**: The `monitor-update-metrics` function uses `(funcall 'timing-duration ...)`
  and `(funcall 'action-step-timing ...)` to avoid circular package dependencies.
  This is fragile and should be replaced with proper package imports or a protocol.
- **Workaround**: None needed; works at runtime but is not idiomatic.

### BUG-003: Template rendering is simplistic
- **Status**: Open
- **Severity**: Medium
- **Module**: `agents.lisp`
- **Description**: The `populate-template` function uses simple `{{variable}}`
  substitution. The Python version uses Jinja2 which supports loops, conditionals,
  filters, etc. Complex prompt templates may not render correctly.
- **Workaround**: Use simple templates without Jinja2 features.
- **Related**: Consider adding cl-template or cl-mustache dependency.

### BUG-004: Memory steps stored in reverse order
- **Status**: Open
- **Severity**: Low
- **Module**: `agents.lisp`
- **Description**: Steps are pushed to the front of the steps list (using `push`),
  which means they're stored in reverse chronological order. The Python version
  appends to the end. This affects `agent-memory-get-full-steps` and `replay`.
- **Workaround**: Use `nreverse` when reading steps, or change to append.

## Closed Bugs

*No bugs have been closed yet.*

---

## How to Report Bugs

Add a new entry with:
- **BUG-NNN**: Sequential number
- **Status**: Open / In Progress / Closed
- **Severity**: Critical / High / Medium / Low
- **Module**: Which file the bug is in
- **Description**: Clear description with steps to reproduce if applicable
- **Workaround**: Any temporary fix
- **Related**: Links to ROADMAP items or ADRs
