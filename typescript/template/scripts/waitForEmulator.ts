import { withDeadline } from '../utils/deadline.util';

export const TIMEOUT_MS = 120_000;
const MAX_DELAY_MS = 8_000;

export class NotEmulatorError extends Error {}

type Bootstrap = (signal: AbortSignal) => Promise<void>;

const retry = async (bootstrap: Bootstrap, signal: AbortSignal): Promise<void> => {
  const deadline = Date.now() + TIMEOUT_MS;
  for (let delay = 1_000; ; delay = Math.min(delay * 2, MAX_DELAY_MS)) {
    signal.throwIfAborted();
    try {
      await bootstrap(signal);
      // A busy event loop can deliver the SDK response before the expired timer fires.
      if (Date.now() >= deadline) {
        throw new Error('Emulator startup timed out.');
      }
      return;
    } catch (error) {
      if (signal.aborted || error instanceof NotEmulatorError || Date.now() + delay >= deadline) {
        throw error;
      }
      console.error(`Waiting for the emulator. Retrying in ${delay / 1000} s.`);
      await new Promise((resolve) => setTimeout(resolve, delay));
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
