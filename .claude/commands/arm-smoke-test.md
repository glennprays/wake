---
description: Run the alarm reliability smoke test (arm a hard-coded group; verify it fires/survives kill+reboot)
argument-hint: "[device-id]"
disable-model-invocation: true
context: fork
agent: tester
---

Run the Wake reliability smoke test. This is the spec §9 step-2 gate: prove the alarm
fires before any UI polish.

1. Confirm a target is connected: `flutter devices`. If `$ARGUMENTS` names a device, use
   `-d $ARGUMENTS`.
2. Build & run the debug app on the device.
3. Drive the smoke-test entrypoint that arms a hard-coded staggered group a minute out.
4. Report whether each gate held: rings over lock screen (sound+vibration), survives
   app-kill, survives reboot. For anything you cannot verify on this device/emulator, say
   so explicitly and point at the manual device checklist in `.claude/rules/testing.md`.

This command is user-invoked only (it has side effects on a device). Never claim a gate
passed that you did not observe.
