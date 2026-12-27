import { afterAll, beforeAll, describe, expect, it, jest } from '@jest/globals';
import { ExportResultCode } from '@opentelemetry/core';
import { OTLPLogExporter } from '@opentelemetry/exporter-logs-otlp-proto';

let utils: typeof import('@utils');

beforeAll(async () => {
    const previous = process.env.OTEL_EXPORTER_OTLP_ENDPOINT;
    process.env.OTEL_EXPORTER_OTLP_ENDPOINT = 'http://127.0.0.1:4318';
    try {
        utils = await import('@utils');
    } finally {
        if (previous === undefined) delete process.env.OTEL_EXPORTER_OTLP_ENDPOINT;
        else process.env.OTEL_EXPORTER_OTLP_ENDPOINT = previous;
    }
});

afterAll(async () => {
    await utils.loggerProvider.shutdown();
});

describe('overlapping log flushes', () => {
    it('should send records emitted during an export in one follow-up batch before returning', async () => {
        const started = Promise.withResolvers<void>();
        const release = Promise.withResolvers<void>();
        const batches: unknown[][] = [];
        const send = jest.spyOn(OTLPLogExporter.prototype, 'export').mockImplementation((records, done) => {
            batches.push(records.map((record) => record.body));
            started.resolve();
            void release.promise.then(() => done({ code: ExportResultCode.SUCCESS }));
        });
        try {
            utils.logger.info('first');
            const first = utils.flushLogs();
            await started.promise;
            utils.logger.info('second');
            const second = utils.flushLogs();
            utils.logger.info('third');
            const third = utils.flushLogs();
            release.resolve();
            await Promise.all([first, second, third]);
            expect(batches).toEqual([['first'], ['second', 'third']]);
        } finally {
            release.resolve();
            send.mockRestore();
        }
    });

    it('should include queue time in the deadline and recover when the active flush fails', async () => {
        jest.useFakeTimers();
        const stalled = Promise.withResolvers<void>();
        const flush = jest.spyOn(utils.loggerProvider, 'forceFlush').mockReturnValueOnce(stalled.promise);
        const diagnostic = jest.spyOn(console, 'error').mockImplementation(() => undefined);
        try {
            const first = utils.flushLogs();
            await jest.advanceTimersByTimeAsync(100);
            const second = utils.flushLogs();
            await jest.advanceTimersByTimeAsync(500);
            await Promise.all([first, second]);
            expect(flush).toHaveBeenCalledTimes(1);
            expect(diagnostic).toHaveBeenCalledTimes(2);
            stalled.reject(new Error('collector failed'));
            await utils.flushLogs();
            expect(flush).toHaveBeenCalledTimes(2);
        } finally {
            stalled.resolve();
            flush.mockRestore();
            diagnostic.mockRestore();
            jest.useRealTimers();
        }
    });
});
