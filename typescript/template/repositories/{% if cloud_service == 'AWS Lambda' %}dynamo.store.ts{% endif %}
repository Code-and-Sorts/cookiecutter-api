import { DynamoDBDocumentClient, GetCommand, PutCommand, ScanCommand } from '@aws-sdk/lib-dynamodb';
import { BaseItemRecord } from '@models';
import { DocumentStore, StoreFactory } from './document.store';

export class DynamoStore<T extends BaseItemRecord> implements DocumentStore<T> {
  constructor(
    private readonly client: DynamoDBDocumentClient,
    private readonly tableName: string,
  ) {}

  read = async (id: string, forWrite = false): Promise<T | undefined> => {
    const { Item } = await this.client.send(new GetCommand({
      TableName: this.tableName,
      Key: { id },
      ConsistentRead: forWrite,
    }));
    return Item as T | undefined;
  };

  query = async (limit: number): Promise<T[]> => {
    // Scan's Limit counts items read before the filter, so page until enough live records are found.
    const items: T[] = [];
    let startKey: Record<string, unknown> | undefined;
    do {
      const { Items, LastEvaluatedKey } = await this.client.send(new ScanCommand({
        TableName: this.tableName,
        FilterExpression: 'isDeleted = :val',
        ExpressionAttributeValues: { ':val': false },
        Limit: limit - items.length,
        ExclusiveStartKey: startKey,
      }));
      items.push(...((Items || []) as T[]));
      startKey = LastEvaluatedKey;
    } while (startKey && items.length < limit);
    return items.slice(0, limit);
  };

  create = async (item: T): Promise<void> => {
    await this.client.send(new PutCommand({
      TableName: this.tableName,
      Item: item,
      ConditionExpression: 'attribute_not_exists(id)',
    }));
  };

  write = async (item: T, read: T): Promise<boolean> => {
    // The timestamp doubles as the version, even for two writes in one millisecond.
    if (item.updatedTimestamp <= read.updatedTimestamp) {
      item.updatedTimestamp = new Date(Date.parse(read.updatedTimestamp) + 1).toISOString();
    }
    await this.client.send(new PutCommand({
      TableName: this.tableName,
      Item: item,
      ConditionExpression: 'updatedTimestamp = :version AND isDeleted = :live',
      ExpressionAttributeValues: { ':version': read.updatedTimestamp, ':live': false },
    }));
    return true;
  };

  softDelete = async (id: string, updatedTimestamp: string, updatedBy?: string): Promise<boolean> => {
    const read = await this.read(id, true);
    if (!read || read.isDeleted) {
      return false;
    }
    const deleted = { ...read, isDeleted: true, updatedTimestamp };
    if (updatedBy === undefined) {
      delete deleted.updatedBy;
    } else {
      deleted.updatedBy = updatedBy;
    }
    return this.write(deleted, read);
  };
}

export const dynamoStoreFactory = (client: DynamoDBDocumentClient): StoreFactory =>
  <T extends BaseItemRecord>(name: string) => new DynamoStore<T>(client, name);
