{%- if cloud_service == 'GCP Cloud Function' -%}
import * as ff from '@google-cloud/functions-framework';
import { detectError, flushLogs, METHOD_NOT_ALLOWED_MESSAGE, NOT_FOUND_MESSAGE, parseJsonBody, parseUserId, USER_ID_HEADER } from '@utils';

export const jsonResponse = async (res: ff.Response, status: number, body: unknown): Promise<void> => {
  // Cloud Run can throttle the CPU as soon as Express ends the response.
  await flushLogs();
  res.status(status).json(body);
};

export const notFound = (res: ff.Response): Promise<void> => jsonResponse(res, 404, { errorMessage: NOT_FOUND_MESSAGE });

export const notAllowed = (res: ff.Response): Promise<void> => jsonResponse(res, 405, { errorMessage: METHOD_NOT_ALLOWED_MESSAGE });

export const errorResponse = (res: ff.Response, error: unknown): Promise<void> => {
  const { status, body } = detectError(error);
  return jsonResponse(res, status, body);
};

// Reads rawBody whatever the Content-Type, so a form or text body is a 400, not accepted.
export const readBody = (req: ff.Request): unknown => parseJsonBody(req.rawBody?.toString('utf8'));

// Node lower-cases incoming header names.
export const userIdFrom = (req: ff.Request): string | undefined => {
  const value = req.headers[USER_ID_HEADER];
  return parseUserId(Array.isArray(value) ? value[0] : value);
};
{%- else -%}
import { APIGatewayProxyEvent, APIGatewayProxyResult } from 'aws-lambda';
import { detectError, METHOD_NOT_ALLOWED_MESSAGE, NOT_FOUND_MESSAGE, parseJsonBody, parseUserId, USER_ID_HEADER } from '@utils';

export const jsonResponse = (statusCode: number, body: unknown): APIGatewayProxyResult => ({
  statusCode,
  headers: { 'Content-Type': 'application/json' },
  body: JSON.stringify(body),
});

export const notFound = (): APIGatewayProxyResult => jsonResponse(404, { errorMessage: NOT_FOUND_MESSAGE });

export const notAllowed = (): APIGatewayProxyResult => jsonResponse(405, { errorMessage: METHOD_NOT_ALLOWED_MESSAGE });

export const errorResponse = (error: unknown): APIGatewayProxyResult => {
  const { status, body } = detectError(error);
  return jsonResponse(status, body);
};

export const readBody = (event: APIGatewayProxyEvent): unknown =>
  parseJsonBody(event.isBase64Encoded && event.body ? Buffer.from(event.body, 'base64').toString('utf8') : event.body);

// API Gateway passes header names in the client's casing.
export const userIdFrom = (event: APIGatewayProxyEvent): string | undefined =>
  parseUserId(Object.entries(event.headers ?? {}).find(([name]) => name.toLowerCase() === USER_ID_HEADER)?.[1]);
{%- endif %}
