// Shared harness for the FoodLink emulator rules tests.
//
// Seeded documents (users, ngoProfiles, donation counters,
// locks, markers, allocations, private docs) are written with
// withSecurityRulesDisabled, as the Firebase Console / owner
// would provision them (notably the Admin account). Client writes
// under test always go through an authenticated (or guest)
// context so the real firestore.rules / storage.rules decide.
//
// Spark model: firestore.rules is document-based only — no custom
// claims, no emailVerified mirror. Contexts still carry mirrored
// claims ({role, accountStatus, verificationStatus}) ONLY because
// the legacy storage.rules (out of scope for the Spark redesign,
// Storage unused) authorises from claims; the mismatch actors
// (adminNoClaim = Admin document, no claims; adminClaimOnly =
// Admin claims, Donor document) prove Firestore ignores claims.

import { readFileSync } from 'node:fs';
import { fileURLToPath } from 'node:url';
import { dirname, join } from 'node:path';
import { initializeTestEnvironment } from '@firebase/rules-unit-testing';
import {
  Timestamp,
  doc,
  serverTimestamp,
  setDoc,
} from 'firebase/firestore';

export { Timestamp, serverTimestamp };

const here = dirname(fileURLToPath(import.meta.url));
const root = join(here, '..', '..');

function emulatorHostPort(envValue, fallbackPort) {
  if (envValue) {
    const [host, port] = envValue.replace(/^https?:\/\//, '').split(':');
    return { host, port: Number(port) };
  }
  return { host: '127.0.0.1', port: fallbackPort };
}

let testEnv = null;
const contexts = new Map();

export async function initEnv() {
  if (testEnv) return testEnv;
  testEnv = await initializeTestEnvironment({
    projectId: 'demo-foodlink',
    firestore: {
      rules: readFileSync(join(root, 'firestore.rules'), 'utf8'),
      ...emulatorHostPort(process.env.FIRESTORE_EMULATOR_HOST, 8080),
    },
    storage: {
      rules: readFileSync(join(root, 'storage.rules'), 'utf8'),
      ...emulatorHostPort(process.env.FIREBASE_STORAGE_EMULATOR_HOST, 9199),
    },
  });
  return testEnv;
}

export async function cleanupEnv() {
  if (testEnv) await testEnv.cleanup();
  testEnv = null;
  contexts.clear();
}

// uid -> auth token claims. email_verified defaults true; the
// *NoEmail actors override it false (protected operations must
// deny them, setup branches must still allow them).
// Provisioned actors carry the full mirrored claims triple
// matching their seeded documents (see header). Mismatch actors:
// adminNoClaim (Admin document, no claims), adminClaimOnly
// (Admin claims, Donor document), ngoNoClaims (verified NGO
// documents, no claims — the pre-backfill account storage.rules
// must deny), ngoWrongRoleClaim (verified verificationStatus
// but Donor role), ngoVerificationSuspended / ngoRejectedClaim
// (active NGO, non-verified verification claim),
// ngoStaleVerifiedClaim (verified claims; the storage test seeds
// suspended/pending documents under it to pin the accepted
// ~1h revocation lag, bounded to photo reads).
const ACTORS = {
  donor1: { role: 'Donor', accountStatus: 'active', verificationStatus: null },
  donor2: { role: 'Donor', accountStatus: 'active', verificationStatus: null },
  donorSuspended: {
    role: 'Donor', accountStatus: 'suspended', verificationStatus: null,
  },
  ngo1: { role: 'NGO', accountStatus: 'active', verificationStatus: 'verified' },
  ngo2: { role: 'NGO', accountStatus: 'active', verificationStatus: 'verified' },
  ngoUnverified: {
    role: 'NGO', accountStatus: 'active', verificationStatus: 'pending',
  },
  ngoSuspended: {
    role: 'NGO', accountStatus: 'suspended', verificationStatus: 'verified',
  },
  ngoNoEmail: {
    email_verified: false,
    role: 'NGO', accountStatus: 'active', verificationStatus: 'verified',
  },
  donorNoEmail: {
    email_verified: false,
    role: 'Donor', accountStatus: 'active', verificationStatus: null,
  },
  adminNoEmail: {
    email_verified: false,
    role: 'Admin', accountStatus: 'active', verificationStatus: null,
  },
  // Unregistered + unverified: registration/setup must still work.
  newDonorNoEmail: { email_verified: false },
  newNgoNoEmail: { email_verified: false },
  admin1: { role: 'Admin', accountStatus: 'active', verificationStatus: null },
  adminNoClaim: {},
  adminClaimOnly: {
    role: 'Admin', accountStatus: 'active', verificationStatus: null,
  },
  adminSuspended: {
    role: 'Admin', accountStatus: 'suspended', verificationStatus: null,
  },
  ngoNoClaims: {},
  ngoWrongRoleClaim: {
    role: 'Donor', accountStatus: 'active', verificationStatus: 'verified',
  },
  ngoVerificationSuspended: {
    role: 'NGO', accountStatus: 'active', verificationStatus: 'suspended',
  },
  ngoRejectedClaim: {
    role: 'NGO', accountStatus: 'active', verificationStatus: 'rejected',
  },
  ngoStaleVerifiedClaim: {
    role: 'NGO', accountStatus: 'active', verificationStatus: 'verified',
  },
  unprovisioned: {},
  shellUser: {},
  shellUser2: {},
  newUser: {},
};

export function ctx(name) {
  if (!contexts.has(name)) {
    if (name === 'guest') {
      contexts.set(name, testEnv.unauthenticatedContext());
    } else {
      contexts.set(
        name,
        testEnv.authenticatedContext(name, {
          email: `${name}@example.com`,
          email_verified: true,
          ...(ACTORS[name] ?? {}),
        }),
      );
    }
  }
  return contexts.get(name);
}

export const db = (name) => ctx(name).firestore();
export const storage = (name) => ctx(name).storage();

// ---- time helpers -------------------------------------------------
// Rules compare against request.time (emulator clock = host
// clock), so all instants are relative to Date.now().
export const hours = (n) => Timestamp.fromMillis(Date.now() + n * 3600e3);
export const days = (n) => hours(n * 24);
export const nowTs = () => Timestamp.fromMillis(Date.now());

// ---- document factories (seeded/trusted shapes) -------------------
function userDoc(displayName, role, accountStatus, extra = {}) {
  return {
    displayName,
    phone: '',
    email: '',
    donorType: role === 'Donor' ? 'Household' : '',
    ...(role ? { role } : {}),
    ...(accountStatus ? { accountStatus } : {}),
    createdAt: hours(-24),
    updatedAt: hours(-24),
    ...extra,
  };
}

function ngoProfile(verificationStatus) {
  return {
    organizationName: 'Org',
    contactPerson: '',
    officialEmail: '',
    phone: '',
    address: '',
    serviceArea: '',
    description: '',
    workingArea: '',
    communitiesServed: '',
    verificationStatus,
    createdAt: hours(-24),
    updatedAt: hours(-24),
  };
}

export function donationDoc(overrides = {}) {
  return {
    donorUid: 'donor1',
    donorName: 'Donor One',
    foodName: 'Bread',
    description: '',
    category: 'Bakery',
    totalQuantity: 100,
    unit: 'portions',
    divisible: true,
    safeUseDeadline: days(3),
    pickupStart: hours(-1),
    pickupEnd: days(2),
    generalArea: 'General Area',
    foodType: '',
    storageMethod: '',
    packagingCondition: '',
    preparedOrPackedAt: null,
    ingredients: '',
    allergens: '',
    declarationAccepted: true,
    imageRefs: [],
    status: 'available',
    cancellationReason: '',
    allocatedQuantity: 0,
    reservedQuantity: 0,
    collectedQuantity: 0,
    remainingQuantity: 100,
    expiredAt: null,
    moderationReason: null,
    statusBeforeReview: null,
    cancelledByAdmin: false,
    lastWorkflowRequestId: null,
    createdAt: hours(-2),
    updatedAt: hours(-2),
    ...overrides,
  };
}

// Client-shaped donation create payload (server timestamps).
export function donationCreate(id, overrides = {}) {
  return donationDoc({
    createdAt: serverTimestamp(),
    updatedAt: serverTimestamp(),
    ...overrides,
  });
}

export function requestDoc(overrides = {}) {
  return {
    donationId: 'don1',
    donorUid: 'donor1',
    ngoUid: 'ngo1',
    donationName: 'Bread',
    ngoName: 'NGO One',
    ngoContact: '',
    requestedQuantity: 40,
    unit: 'portions',
    proposedPickupTime: hours(6),
    confirmedPickupTime: null,
    status: 'pending',
    message: '',
    reason: '',
    collectedQuantity: 0,
    collectedAt: null,
    deliveredAt: null,
    distributedQuantity: 0,
    beneficiaryCount: 0,
    distributionNote: '',
    rescheduleProposal: null,
    noShowReport: null,
    expiredAt: null,
    collectionRejection: null,
    remainingAfterDistribution: 0,
    distributionException: null,
    statusBeforeDispute: null,
    handover: null,
    createdAt: hours(-1),
    updatedAt: hours(-1),
    ...overrides,
  };
}

export function requestCreate(overrides = {}) {
  return requestDoc({
    createdAt: serverTimestamp(),
    updatedAt: serverTimestamp(),
    ...overrides,
  });
}

export function lockDoc(overrides = {}) {
  return {
    donationId: 'don1',
    donorUid: 'donor1',
    ngoUid: 'ngo1',
    requestId: 'req1',
    status: 'active',
    createdAt: hours(-1),
    updatedAt: hours(-1),
    ...overrides,
  };
}

export function allocationDoc(overrides = {}) {
  return {
    donationId: 'don1',
    donorUid: 'donor1',
    ngoUid: 'ngo1',
    reservedQuantity: 40,
    collectedQuantity: 0,
    status: 'active',
    createdAt: hours(-1),
    updatedAt: hours(-1),
    ...overrides,
  };
}

export function markerDoc(overrides = {}) {
  return {
    requestId: 'req1',
    active: true,
    approvedAt: hours(-1),
    updatedAt: hours(-1),
    ...overrides,
  };
}

export function donationPrivateDoc(overrides = {}) {
  return {
    donorUid: 'donor1',
    exactAddress: '1 Exact Street',
    pickupInstructions: 'Ring the bell',
    donorContact: '0300-0000000',
    createdAt: hours(-1),
    updatedAt: hours(-1),
    ...overrides,
  };
}

export function codePrivateDoc(overrides = {}) {
  return {
    donationId: 'don1',
    donorUid: 'donor1',
    ngoUid: 'ngo1',
    pickupCode: '123456',
    failedCodeAttempts: 0,
    pickupInstructions: '',
    createdAt: hours(-1),
    updatedAt: hours(-1),
    ...overrides,
  };
}

export function attemptDoc(overrides = {}) {
  return {
    donationId: 'don1',
    donorUid: 'donor1',
    ngoUid: 'ngo1',
    attemptedCode: '123456',
    attemptCount: 1,
    updatedAt: hours(-1),
    ...overrides,
  };
}

// Counters/status for a donation with req1 (40 of 100) approved.
export const approvedDonation = (overrides = {}) =>
  donationDoc({
    status: 'partiallyReserved',
    allocatedQuantity: 40,
    reservedQuantity: 40,
    collectedQuantity: 0,
    remainingQuantity: 60,
    lastWorkflowRequestId: 'req1',
    ...overrides,
  });

// ---- seeding ------------------------------------------------------
// Runs fn with a rules-disabled Firestore handle.
export async function seed(fn) {
  await testEnv.withSecurityRulesDisabled(async (c) => {
    await fn(c.firestore());
  });
}

export async function seedDoc(path, data) {
  await seed(async (d) => {
    await setDoc(doc(d, path), data);
  });
}

async function seedBase(d) {
  const users = {
    donor1: userDoc('Donor One', 'Donor', 'active'),
    donor2: userDoc('Donor Two', 'Donor', 'active'),
    donorSuspended: userDoc('Donor Suspended', 'Donor', 'suspended'),
    ngo1: userDoc('NGO One', 'NGO', 'active'),
    ngo2: userDoc('NGO Two', 'NGO', 'active'),
    ngoUnverified: userDoc('NGO Unverified', 'NGO', 'active'),
    ngoSuspended: userDoc('NGO Suspended', 'NGO', 'suspended'),
    ngoNoEmail: userDoc('NGO No Email', 'NGO', 'active'),
    donorNoEmail: userDoc('Donor No Email', 'Donor', 'active'),
    adminNoEmail: userDoc('Admin No Email', 'Admin', 'active'),
    admin1: userDoc('Admin One', 'Admin', 'active'),
    adminNoClaim: userDoc('Admin No Claim', 'Admin', 'active'),
    // Claim says Admin, document says Donor: Firestore must fail.
    adminClaimOnly: userDoc('Claim Only', 'Donor', 'active'),
    adminSuspended: userDoc('Admin Suspended', 'Admin', 'suspended'),
    // Legacy shells: no role/accountStatus keys yet.
    shellUser: userDoc('Shell User', null, null),
    shellUser2: userDoc('Shell User Two', null, null),
    // unprovisioned / newUser deliberately have no document.
  };
  for (const [uid, data] of Object.entries(users)) {
    await setDoc(doc(d, `users/${uid}`), {
      ...data,
      email: `${uid}@example.com`,
    });
  }
  const profiles = {
    ngo1: 'verified',
    ngo2: 'verified',
    ngoUnverified: 'pending',
    ngoSuspended: 'verified',
    ngoNoEmail: 'verified',
  };
  for (const [uid, status] of Object.entries(profiles)) {
    await setDoc(doc(d, `ngoProfiles/${uid}`), ngoProfile(status));
  }
  await setDoc(doc(d, 'donations/don1'), donationDoc());
}

// Clear Firestore, reseed trusted base data, then run the test's
// own seeding callback (rules-disabled handle) if given.
//
// ISOLATION: all three test files share one emulator project and
// reset state in beforeEach. They MUST run sequentially
// (package.json: node --test --test-concurrency=1). Parallel file
// processes clear/reseed under each other, which produced
// Transaction lock timeouts in clearFirestore and cross-file
// interference (e.g. a storage test's seeded donation status
// being reset to the base seed mid-test, making denied uploads
// unexpectedly succeed).
export async function reset(seedFn) {
  await testEnv.clearFirestore();
  await seed(async (d) => {
    await seedBase(d);
    if (seedFn) await seedFn(d);
  });
}

export async function resetStorage() {
  await testEnv.clearStorage();
}
