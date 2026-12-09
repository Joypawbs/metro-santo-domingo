import { initializeApp } from 'firebase/app';
import { getAuth, GoogleAuthProvider } from 'firebase/auth';
import {
  collection,
  deleteDoc,
  doc,
  getDocFromServer,
  getFirestore,
  onSnapshot,
  query,
  serverTimestamp,
  setDoc,
  where,
} from 'firebase/firestore';
import firebaseConfig from '../../firebase-applet-config.json';

const app = initializeApp(firebaseConfig);
export const db = getFirestore(app, firebaseConfig.firestoreDatabaseId);
export const auth = getAuth(app);
export const googleAuthProvider = new GoogleAuthProvider();

export enum OperationType {
  CREATE = 'create',
  UPDATE = 'update',
  DELETE = 'delete',
  LIST = 'list',
  GET = 'get',
  WRITE = 'write',
}

export interface FirestoreErrorInfo {
  error: string;
  operationType: OperationType;
  path: string | null;
  authInfo: {
    userId?: string | null;
    email?: string | null;
    emailVerified?: boolean | null;
    isAnonymous?: boolean | null;
    tenantId?: string | null;
    providerInfo?: {
      providerId?: string | null;
      email?: string | null;
    }[];
  };
}

export function handleFirestoreError(
  error: unknown,
  operationType: OperationType,
  path: string | null
): never {
  const errInfo: FirestoreErrorInfo = {
    error: error instanceof Error ? error.message : String(error),
    authInfo: {
      userId: auth.currentUser?.uid,
      email: auth.currentUser?.email,
      emailVerified: auth.currentUser?.emailVerified,
      isAnonymous: auth.currentUser?.isAnonymous,
      tenantId: auth.currentUser?.tenantId,
      providerInfo:
        auth.currentUser?.providerData?.map((provider) => ({
          providerId: provider.providerId,
          email: provider.email,
        })) || [],
    },
    operationType,
    path,
  };
  console.error('Firestore Error: ', JSON.stringify(errInfo));
  throw new Error(JSON.stringify(errInfo));
}

/**
 * Validate connection to Firestore on startup as required by Firebase skill.
 */
export async function testConnection(): Promise<void> {
  try {
    await getDocFromServer(doc(db, 'test', 'connection'));
  } catch (error) {
    if (error instanceof Error && error.message.includes('the client is offline')) {
      console.error('Please check your Firebase configuration.');
    }
  }
}

// Execute startup connectivity check
testConnection();

export interface SavedRouteRecord {
  id: string;
  userId: string;
  label: string;
  originStationId: string;
  destinationStationId: string;
  requireStepFree: boolean;
  includeBusCorridor: boolean;
  estimatedFareDOP: number;
  createdAt?: unknown;
}

export interface StationValidationRecord {
  id: string;
  userId: string;
  stationId: string;
  stationName: string;
  verifiedLat: number;
  verifiedLng: number;
  distanceToTrackMeters: number;
  status: 'CONFIRMED' | 'NEEDS_CORRECTION' | 'ACCESSIBILITY_ISSUE';
  notes: string;
  createdAt?: unknown;
}

const ID_REGEX = /^[a-zA-Z0-9_\-]+$/;

function sanitizeSafeId(raw: string): string {
  const cleaned = raw.replace(/[^a-zA-Z0-9_\-]/g, '_').slice(0, 128);
  return cleaned.length > 0 ? cleaned : `id_${Date.now()}`;
}

export async function createSavedRouteInFirestore(
  payload: Omit<SavedRouteRecord, 'id' | 'createdAt'>
): Promise<string> {
  const routeId = sanitizeSafeId(`route_${Date.now()}_${Math.random().toString(36).slice(2, 7)}`);
  const path = `saved_routes/${routeId}`;
  const cleanLabel = payload.label.trim().slice(0, 80) || 'Ruta Favorita';
  const cleanOrigin = ID_REGEX.test(payload.originStationId)
    ? payload.originStationId.slice(0, 64)
    : 'L1_MAMA_TINGO';
  const cleanDest = ID_REGEX.test(payload.destinationStationId)
    ? payload.destinationStationId.slice(0, 64)
    : 'L1_CENTRO_DE_LOS_HEROES';
  const validFare = payload.estimatedFareDOP === 35 ? 35 : 20;

  try {
    await setDoc(doc(db, 'saved_routes', routeId), {
      userId: payload.userId,
      label: cleanLabel,
      originStationId: cleanOrigin,
      destinationStationId: cleanDest,
      requireStepFree: Boolean(payload.requireStepFree),
      includeBusCorridor: Boolean(payload.includeBusCorridor),
      estimatedFareDOP: validFare,
      createdAt: serverTimestamp(),
    });
    return routeId;
  } catch (error) {
    handleFirestoreError(error, OperationType.CREATE, path);
  }
}

export async function deleteSavedRouteFromFirestore(routeId: string): Promise<void> {
  const path = `saved_routes/${routeId}`;
  try {
    await deleteDoc(doc(db, 'saved_routes', routeId));
  } catch (error) {
    handleFirestoreError(error, OperationType.DELETE, path);
  }
}

export async function createStationValidationInFirestore(
  payload: Omit<StationValidationRecord, 'id' | 'createdAt'>
): Promise<string> {
  const validationId = sanitizeSafeId(`val_${Date.now()}_${Math.random().toString(36).slice(2, 7)}`);
  const path = `station_validations/${validationId}`;
  const clampedLat = Math.max(17.0, Math.min(20.5, Number(payload.verifiedLat) || 18.48));
  const clampedLng = Math.max(-72.5, Math.min(-68.0, Number(payload.verifiedLng) || -69.91));
  const clampedDist = Math.max(0, Math.min(5000, Number(payload.distanceToTrackMeters) || 0));
  const cleanNotes = (payload.notes.trim() || 'Validado por auditoría técnica').slice(0, 500);

  try {
    await setDoc(doc(db, 'station_validations', validationId), {
      userId: payload.userId,
      stationId: sanitizeSafeId(payload.stationId).slice(0, 64),
      stationName: payload.stationName.trim().slice(0, 120) || 'Estación SD',
      verifiedLat: clampedLat,
      verifiedLng: clampedLng,
      distanceToTrackMeters: clampedDist,
      status: payload.status,
      notes: cleanNotes,
      createdAt: serverTimestamp(),
    });
    return validationId;
  } catch (error) {
    handleFirestoreError(error, OperationType.CREATE, path);
  }
}

export function subscribeToUserSavedRoutes(
  userId: string,
  onData: (routes: SavedRouteRecord[]) => void
): () => void {
  const q = query(collection(db, 'saved_routes'), where('userId', '==', userId));
  return onSnapshot(
    q,
    (snapshot) => {
      const list: SavedRouteRecord[] = snapshot.docs.map((d) => ({
        id: d.id,
        ...(d.data() as Omit<SavedRouteRecord, 'id'>),
      }));
      onData(list);
    },
    (error) => {
      handleFirestoreError(error, OperationType.LIST, 'saved_routes');
    }
  );
}

export function subscribeToUserValidations(
  userId: string,
  onData: (reports: StationValidationRecord[]) => void
): () => void {
  const q = query(collection(db, 'station_validations'), where('userId', '==', userId));
  return onSnapshot(
    q,
    (snapshot) => {
      const list: StationValidationRecord[] = snapshot.docs.map((d) => ({
        id: d.id,
        ...(d.data() as Omit<StationValidationRecord, 'id'>),
      }));
      onData(list);
    },
    (error) => {
      handleFirestoreError(error, OperationType.LIST, 'station_validations');
    }
  );
}
