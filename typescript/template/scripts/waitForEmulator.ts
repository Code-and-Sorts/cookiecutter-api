import { withDeadline } from '../utils/deadline.util';

export const TIMEOUT_MS = 120_000;
const MAX_DELAY_MS = 8_000;

export class NotEmulatorError extends Error {}

type Bootstrap = (signal: AbortSignal) => Promise<void>;

const retry = async (bootstrap: Bootstrap, signal: AbortSignal): Promise<void> => {
  const deadline = Date.now() + TIMEOUT_MS;
  for (let delay = 1_000; ; delay = Math.min(delay * 2, MAX_DELAY_MS)) {
    signal.throwIfAborted();
    if (Date.now() >= deadline) {
      throw new Error('Emulator startup timed out.');
    }
    try {
      await bootstrap(signal);
      // A busy event loop can deliver the SDK response before the expired timer fires.
      if (Date.now() >= deadline) {
        throw new Error('Emulator startup timed out.');
      }
      return;
    } catch (error) {
      const remaining = deadline - Date.now();
      if (signal.aborted || error instanceof NotEmulatorError || remaining <= 0) {
        throw error;
      }
      // Leave room for a final probe when the normal backoff would exhaust the budget.
      const wait = Math.min(delay, remaining > 500 ? remaining - 500 : remaining);
      if (wait < remaining) {
        console.error(`Waiting for the emulator. Retrying in ${wait / 1000} s.`);
      }
      await new Promise((resolve) => setTimeout(resolve, wait));
    }
  }
};

export const waitForEmulator = async (bootstrap: Bootstrap): Promise<void> => {
  const controller = new AbortController();
  try {
    await withDeadline(retry(bootstrap, controller.signal), TIMEOUT_MS);
  } finally {
    controller.abort();
  }
};
