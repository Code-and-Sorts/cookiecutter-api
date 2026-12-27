import { describe, it, expect, beforeEach, jest } from '@jest/globals';
import { DynamoDBDocumentClient } from '@aws-sdk/lib-dynamodb';
import { DynamoStore, dynamoStoreFactory } from '@repositories';
import { MockFn } from '../../test/mocks';

const id = '28535ae3-2f1b-4e81-ba13-0f46a0c74ea0';
const record = {
    id,
    name: 'mock',
    isDeleted: false,
    createdTimestamp: '2024-03-24T00:00:00.000Z',
    updatedTimestamp: '2024-03-24T00:00:00.000Z',
};
const other = { ...record, id: 'cb8b2d40-edcc-4ac7-93ba-207408b23c8a' };

describe('DynamoStore', () => {
    const send = jest.fn<MockFn>();
    const client = { send } as unknown as DynamoDBDocumentClient;
    const store = new DynamoStore<typeof record>(client, 'animals');
    const input = (call: number) => send.mock.calls[call][0].input;

    beforeEach(() => {
        jest.resetAllMocks();
    });

    it('should get an item by id', async () => {
        send.mockResolvedValueOnce({ Item: record });
        expect(await store.read(id)).toEqual(record);
        expect(input(0)).toEqual({ TableName: 'animals', Key: { id }, ConsistentRead: false });
        send.mockResolvedValueOnce({});
        expect(await store.read(id)).toBeUndefined();
    });

    it('should read the latest version before a conditional write', async () => {
        send.mockResolvedValueOnce({ Item: record });
        await store.read(id, true);
        expect(input(0).ConsistentRead).toBe(true);
    });

    it('should scan live items', async () => {
        send.mockResolvedValue({ Items: [record, other] });
        expect(await store.query(100)).toEqual([record, other]);
        expect(input(0)).toMatchObject({ TableName: 'animals', FilterExpression: 'isDeleted = :val', Limit: 100 });
    });

    it('should return an empty list when the scan finds nothing', async () => {
        send.mockResolvedValue({ Items: undefined });
        expect(await store.query(100)).toEqual([]);
    });

    it('should keep scanning until the limit is reached or the table ends', async () => {
        send
            .mockResolvedValueOnce({ Items: [], LastEvaluatedKey: { id: 'a' } })
            .mockResolvedValueOnce({ Items: [record], LastEvaluatedKey: { id: 'b' } })
            .mockResolvedValueOnce({ Items: [other] });
        expect(await store.query(5)).toEqual([record, other]);
        expect(send).toHaveBeenCalledTimes(3);
        expect(input(1)).toMatchObject({ ExclusiveStartKey: { id: 'a' }, Limit: 5 });
        expect(input(2)).toMatchObject({ ExclusiveStartKey: { id: 'b' }, Limit: 4 });
    });

    it('should stop scanning once the limit is reached', async () => {
        send.mockResolvedValue({ Items: [record, other], LastEvaluatedKey: { id: 'a' } });
        expect(await store.query(1)).toEqual([record]);
        expect(send).toHaveBeenCalledTimes(1);
    });

    it('should put the item on create and write', async () => {
        send.mockResolvedValue({});
        await store.create(record);
        const changed = { ...record, name: 'changed' };
        expect(await store.write(changed, record)).toBe(true);
        expect(input(0)).toEqual({ TableName: 'animals', Item: record, ConditionExpression: 'attribute_not_exists(id)' });
        expect(input(1)).toEqual({
            TableName: 'animals',
            Item: { ...changed, updatedTimestamp: '2024-03-24T00:00:00.001Z' },
            ConditionExpression: 'updatedTimestamp = :version AND isDeleted = :live',
            ExpressionAttributeValues: { ':version': record.updatedTimestamp, ':live': false },
        });
        expect(changed.updatedTimestamp).toBe('2024-03-24T00:00:00.001Z');
    });

    it('should advance the version on soft delete even when the clock is behind', async () => {
        const stored = { ...record, updatedTimestamp: '2024-03-24T00:00:00.001Z', updatedBy: 'editor' };
        send.mockResolvedValueOnce({ Item: stored }).mockResolvedValueOnce({});
        expect(await store.softDelete(id, record.updatedTimestamp)).toBe(true);
        expect(input(0)).toEqual({ TableName: 'animals', Key: { id }, ConsistentRead: true });
        expect(input(1)).toEqual({
            TableName: 'animals',
            Item: { ...record, isDeleted: true, updatedTimestamp: '2024-03-24T00:00:00.002Z' },
            ConditionExpression: 'updatedTimestamp = :version AND isDeleted = :live',
            ExpressionAttributeValues: { ':version': stored.updatedTimestamp, ':live': false },
        });
    });

    it('should record the deleter and use the clock when it is ahead', async () => {
        send.mockResolvedValueOnce({ Item: record }).mockResolvedValueOnce({});
        const now = '2025-01-01T00:00:00.000Z';
        expect(await store.softDelete(id, now, 'deleter')).toBe(true);
        expect(input(1).Item).toEqual({ ...record, isDeleted: true, updatedTimestamp: now, updatedBy: 'deleter' });
    });

    it('should leave a missing or already deleted item alone', async () => {
        send.mockResolvedValueOnce({}).mockResolvedValueOnce({ Item: { ...record, isDeleted: true } });
        expect(await store.softDelete(id, record.updatedTimestamp)).toBe(false);
        expect(await store.softDelete(id, record.updatedTimestamp)).toBe(false);
        expect(send).toHaveBeenCalledTimes(2);
    });

    it('should propagate a conflicting write during delete', async () => {
        const error = Object.assign(new Error('conflict'), { name: 'ConditionalCheckFailedException' });
        send.mockResolvedValueOnce({ Item: record }).mockRejectedValueOnce(error);
        await expect(store.softDelete(id, record.updatedTimestamp)).rejects.toBe(error);
    });

    it('should open a store per table', () => {
        expect(dynamoStoreFactory(client)('animals')).toBeInstanceOf(DynamoStore);
    });
});
