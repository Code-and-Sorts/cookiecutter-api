{%- if cloud_service == 'Azure Function App' %}
import { CosmosClient, PartitionKeyKind } from '@azure/cosmos';
import { cosmosClientOptions } from '@config/container';
{%- elif cloud_service == 'AWS Lambda' %}
import { CreateTableCommand, DynamoDBClient, waitUntilTableExists } from '@aws-sdk/client-dynamodb';
import { dynamoDbClientConfig } from '@config/container';
{%- endif %}
import { env } from '@models';

const TIMEOUT_MS = 120_000;
const MAX_DELAY_MS = 8_000;

class NotEmulatorError extends Error {}
{%- if cloud_service != 'GCP Cloud Function' %}
{%- set prefix = 'COSMOS_CONTAINER_' if cloud_service == 'Azure Function App' else 'DYNAMODB_TABLE_NAME_' %}

const storeNames = (): string[] =>
  [
{%- for container in resources | map(attribute='container') | unique %}
    env.{{ prefix }}{{ container | upper | replace('-', '_') }},
{%- endfor %}
  ]
    .filter((name, index, names) => names.indexOf(name) === index)
    .sort();
{%- endif %}
{%- if cloud_service == 'Azure Function App' %}

const bootstrap = async (): Promise<void> => {
  if (!env.COSMOS_DB_EMULATOR) {
    throw new NotEmulatorError('COSMOS_DB_EMULATOR is not true; refusing to create containers outside the emulator.');
  }
  const client = new CosmosClient(cosmosClientOptions(env));
  try {
    const { database } = await client.databases.createIfNotExists({ id: env.COSMOS_DB_DATABASE_NAME });
    for (const name of storeNames()) {
      // The emulator stores the definition as sent, and SDKs in other languages require its kind.
      await database.containers.createIfNotExists({
        id: name,
        partitionKey: { paths: ['/id'], kind: PartitionKeyKind.Hash },
      });
    }
  } finally {
    client.dispose();
  }
};
{%- elif cloud_service == 'GCP Cloud Function' %}

const bootstrap = async (): Promise<void> => {
  const host = env.FIRESTORE_EMULATOR_HOST;
  if (!host) {
    throw new NotEmulatorError('FIRESTORE_EMULATOR_HOST is not set; refusing to run outside the emulator.');
  }
  const response = await fetch(`http://${host}/`, { signal: AbortSignal.timeout(5_000) });
  if ((await response.text()).trim() !== 'Ok') {
    throw new Error('Unexpected response from the Firestore emulator.');
  }
};
{%- else %}

const bootstrap = async (): Promise<void> => {
  if (!env.AWS_ENDPOINT_URL_DYNAMODB) {
    throw new NotEmulatorError('AWS_ENDPOINT_URL_DYNAMODB is not set; refusing to create tables outside the emulator.');
  }
  const client = new DynamoDBClient(dynamoDbClientConfig);
  try {
    for (const name of storeNames()) {
      try {
        await client.send(
          new CreateTableCommand({
            TableName: name,
            AttributeDefinitions: [{ AttributeName: 'id', AttributeType: 'S' }],
            KeySchema: [{ AttributeName: 'id', KeyType: 'HASH' }],
            BillingMode: 'PAY_PER_REQUEST',
          }),
        );
      } catch (error) {
        if (error?.name !== 'ResourceInUseException') {
          throw error;
        }
      }
      await waitUntilTableExists({ client, maxWaitTime: 30 }, { TableName: name });
    }
  } finally {
    client.destroy();
  }
};
{%- endif %}

const main = async (): Promise<void> => {
  const deadline = Date.now() + TIMEOUT_MS;
  for (let delay = 1_000; ; delay = Math.min(delay * 2, MAX_DELAY_MS)) {
    try {
      await bootstrap();
      console.log('Emulator is ready.');
      return;
    } catch (error) {
      if (error instanceof NotEmulatorError || Date.now() + delay > deadline) {
        throw error;
      }
      console.error(`Waiting for the emulator. Retrying in ${delay / 1000} s.`);
      await new Promise((resolve) => setTimeout(resolve, delay));
    }
  }
};

main().catch((error: unknown) => {
  // SDK errors can include credentials and connection settings.
  console.error(
    error instanceof NotEmulatorError ? error.message : `The emulator was not ready within ${TIMEOUT_MS / 1000} s.`,
  );
  process.exit(1);
});
