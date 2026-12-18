/**
 * Mirrors lib/core/state_hooks.dart: remember() marks the time of the last
 * local write so the auto-sync does not notify the user about memories they
 * just wrote themselves.
 */
let _lastWrite: number = 0;

export function markLocalWrite(): void {
  _lastWrite = Date.now();
}

export function getLastWrite(): number {
  return _lastWrite;
}
