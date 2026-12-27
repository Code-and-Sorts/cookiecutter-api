import { CollectionReference, FieldPath, FieldValue, Firestore, Timestamp } from '@google-cloud/firestore';
import { BaseItemRecord } from '@models';
import { DocumentStore, StoreFactory } from './document.store';

export class FirestoreStore<T extends BaseItemRecord> implements DocumentStore<T> {
  private readonly versions = new WeakMap<T, Timestamp>();

  constructor(private readonly collection: CollectionReference) {}

  read = async (id: string): Promise<T | undefined> => {
    const doc = await this.collection.doc(id).get();
    if (!doc.exists) {
      return undefined;
    }
    const item = doc.data() as T;
    this.versions.set(item, doc.updateTime);
    return item;
  };

  query = async (limit: number): Promise<T[]> => {
    const snapshot = await this.collection.where('isDeleted', '==', false).limit(limit).get();
    return snapshot.docs.map((doc) => doc.data() as T);
  };

  create = async (item: T): Promise<void> => {
    await this.collection.doc(item.id).create(item);
  };

  private precondition(read: T) {
    const lastUpdateTime = this.versions.get(read);
    if (!lastUpdateTime) {
      throw new Error('Missing Firestore snapshot version.');
    }
    return { lastUpdateTime };
  }

  write = async (item: T, read: T): Promise<boolean> => {
    // Firestore interprets string keys as paths, even for literal top-level names containing dots.
    const { id, ...fields } = item;
    const changes: unknown[] = [];
    for (const [key, value] of Object.entries(fields)) {
      changes.push(new FieldPath(key), value);
    }
    for (const key of Object.keys(read)) {
      if (!Object.hasOwn(item, key)) {
        changes.push(new FieldPath(key), FieldValue.delete());
      }
    }
    await this.collection.doc(id).update(new FieldPath('id'), id, ...changes, this.precondition(read));
    return true;
  };

  softDelete = async (id: string, updatedTimestamp: string, updatedBy?: string): Promise<boolean> => {
    const current = await this.read(id);
    if (!current || current.isDeleted) {
      return false;
    }
    await this.collection.doc(id).update(
      { isDeleted: true, updatedTimestamp, updatedBy: updatedBy ?? FieldValue.delete() },
      this.precondition(current),
    );
    return true;
  };
}

export const firestoreStoreFactory = (client: Firestore): StoreFactory =>
  <T extends BaseItemRecord>(name: string) => new FirestoreStore<T>(client.collection(name));
