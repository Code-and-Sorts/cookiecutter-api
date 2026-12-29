import { describe, it, expect, beforeAll, jest } from '@jest/globals';
import { HttpResponseInit } from '@azure/functions';
import document from '../../openapi.json' with { type: 'json' };
import { MockFn, mockController, mockFunctionsApp } from '../../test/mocks';

jest.unstable_mockModule('@azure/functions', () => ({ app: mockFunctionsApp() }));
jest.unstable_mockModule('@config/container', () => ({
{%- for resource in resources %}
    {{ resource.name | to_lower_camel }}Controller: mockController(),
{%- endfor %}
}));

type Registration = { methods: string[]; route: string; authLevel: string; handler: () => Promise<HttpResponseInit> };
let registrations: Record<string, Registration>;

beforeAll(async () => {
    const { app } = await import('@azure/functions');
    await import('../openapi.http');
{%- if health_endpoint %}
    await import('../health');
{%- endif %}
{%- for resource in resources %}
    await import('../{{ resource.name | to_lower_camel }}');
{%- endfor %}
    registrations = Object.fromEntries((app.http as jest.Mock<MockFn>).mock.calls.map(([name, options]) => [name, options]));
});

describe('OpenAPI', () => {
    it('serves the document anonymously', async () => {
        expect(registrations.openapi).toMatchObject({ methods: ['GET'], route: 'openapi.json', authLevel: 'anonymous' });
        expect(await registrations.openapi.handler()).toEqual({
            status: 200,
            body: JSON.stringify(document),
            headers: { 'Content-Type': 'application/json' },
        });
    });

    it('documents exactly the registered HTTP functions', () => {
        const registered = Object.values(registrations).flatMap(({ route, methods }) =>
            methods.map((method) => method.toLowerCase() + ' /' + route),
        );
        const described = Object.entries(document.paths).flatMap(([path, entry]) =>
            Object.keys(entry).filter((key) => key !== 'parameters').map((method) => method + ' ' + path),
        );
        expect(registered.sort()).toEqual(described.sort());
    });
});
