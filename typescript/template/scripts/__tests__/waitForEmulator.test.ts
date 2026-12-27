import { afterEach, describe, expect, it, jest } from '@jest/globals';
import { NotEmulatorError, waitForEmulator } from '../waitForEmulator';

describe('waitForEmulator', () => {
    afterEach(() => {
        jest.useRealTimers();
        jest.restoreAllMocks();
    });

    it('cancels a pending retry at the original two-minute deadline', async () => {
        jest.useFakeTimers();
        jest.spyOn(console, 'error').mockImplementation(() => undefined);
        const bootstrap = jest.fn<(signal: AbortSignal) => Promise<void>>()
            .mockRejectedValueOnce(new Error('not ready'))
            .mockImplementationOnce(() => new Promise(() => undefined));

        const result = expect(waitForEmulator(bootstrap)).rejects.toThrow(/timed out/);
        await jest.advanceTimersByTimeAsync(119_999);
        expect(bootstrap).toHaveBeenCalledTimes(2);
        const signal = bootstrap.mock.calls[1][0];
        expect(signal.aborted).toBe(false);
        await jest.advanceTimersByTimeAsync(1);
        await result;
        expect(signal.aborted).toBe(true);
    });

    it('probes again in the final second without extending the deadline', async () => {
        jest.useFakeTimers({ now: 0 });
        jest.spyOn(console, 'error').mockImplementation(() => undefined);
        const ready = waitForEmulator(async () => {
            if (Date.now() < 119_500) {
                throw new Error('not ready');
            }
        });
        const result = expect(ready).resolves.toBeUndefined();
        await jest.advanceTimersByTimeAsync(119_500);
        await result;
        expect(jest.getTimerCount()).toBe(0);
    });

    it('rejects late success even if the deadline timer has not fired yet', async () => {
        jest.useFakeTimers();
        await expect(waitForEmulator(async () => {
            jest.setSystemTime(Date.now() + 133_000);
        })).rejects.toThrow(/timed out/);
    });

    it('clears the timer on success', async () => {
        jest.useFakeTimers();
        await waitForEmulator(async () => undefined);
        expect(jest.getTimerCount()).toBe(0);
    });

    it('refuses non-emulator settings without retrying', async () => {
        jest.useFakeTimers();
        const error = new NotEmulatorError('missing setting');
        await expect(waitForEmulator(async () => { throw error; })).rejects.toBe(error);
        expect(jest.getTimerCount()).toBe(0);
    });
});
