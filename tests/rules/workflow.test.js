// Full legitimate workflow batches (request create -> approve ->
// confirm -> code attempt -> collect -> deliver) plus the
// Phase 8 binding checks: counter forgery, forged handover, and
// terminal transitions that omit lock/marker/allocation cleanup.
// The full batches also probe Firestore document-access-call
// limits: if a batch exceeds them the emulator denies it and
// these tests fail loudly.

import { describe, it, before, after, beforeEach } from 'node:test';
import { assertFails, assertSucceeds } from '@firebase/rules-unit-testing';
import {
  deleteDoc,
  doc,
  getDoc,
  setDoc,
  updateDoc,
  writeBatch,
} from 'firebase/firestore';
import {
  allocationDoc,
  approvedDonation,
  attemptDoc,
  cleanupEnv,
  codePrivateDoc,
  db,
  donationDoc,
  donationPrivateDoc,
  hours,
  initEnv,
  lockDoc,
  markerDoc,
  nowTs,
  requestCreate,
  requestDoc,
  reset,
  seedDoc,
  serverTimestamp,
} from './helpers.js';

before(initEnv);
after(cleanupEnv);
beforeEach(async () => reset());

const ref = (actor, path) => doc(db(actor), path);
const upd = (actor, path, data) =>
  updateDoc(ref(actor, path), { ...data, updatedAt: serverTimestamp() });

// ---- batch builders (mirror the Dart planner shapes) --------------
function createBatch(actor = 'ngo1') {
  const batch = writeBatch(db(actor));
  batch.set(ref(actor, 'pickupRequests/req1'), requestCreate());
  batch.set(
    ref(actor, 'activePickupRequests/don1_ngo1'),
    lockDoc({ createdAt: serverTimestamp(), updatedAt: serverTimestamp() }),
  );
  return batch.commit();
}

function approveBatch(actor = 'donor1', opts = {}) {
  const batch = writeBatch(db(actor));
  batch.update(ref(actor, 'pickupRequests/req1'), {
    status: 'approved',
    updatedAt: serverTimestamp(),
  });
  if (!opts.omitAllocation) {
    batch.set(
      ref(actor, 'allocations/req1'),
      allocationDoc({
        createdAt: serverTimestamp(),
        updatedAt: serverTimestamp(),
      }),
    );
  }
  if (!opts.omitMarker) {
    batch.set(
      ref(actor, 'donationPrivate/don1/approvedNgos/ngo1'),
      markerDoc({ approvedAt: nowTs(), updatedAt: serverTimestamp() }),
    );
  }
  batch.update(ref(actor, 'donations/don1'), {
    status: 'partiallyReserved',
    allocatedQuantity: 40,
    reservedQuantity: 40,
    collectedQuantity: 0,
    remainingQuantity: 60,
    lastWorkflowRequestId: 'req1',
    updatedAt: serverTimestamp(),
    ...(opts.donation ?? {}),
  });
  return batch.commit();
}

function confirmBatch(actor = 'donor1', opts = {}) {
  const batch = writeBatch(db(actor));
  batch.update(ref(actor, 'pickupRequests/req1'), {
    status: 'scheduled',
    confirmedPickupTime: hours(6),
    updatedAt: serverTimestamp(),
  });
  batch.set(
    ref(actor, 'donationPrivate/don1'),
    donationPrivateDoc({
      createdAt: serverTimestamp(),
      updatedAt: serverTimestamp(),
    }),
  );
  if (!opts.omitCode) {
    batch.set(
      ref(actor, 'pickupRequestPrivate/req1'),
      codePrivateDoc({
        createdAt: serverTimestamp(),
        updatedAt: serverTimestamp(),
      }),
    );
  }
  batch.update(ref(actor, 'donationPrivate/don1/approvedNgos/ngo1'), {
    active: true,
    approvedAt: nowTs(),
    updatedAt: serverTimestamp(),
  });
  // Zero-delta donation write naming the transitioning request.
  batch.update(ref(actor, 'donations/don1'), {
    status: 'partiallyReserved',
    allocatedQuantity: 40,
    reservedQuantity: 40,
    collectedQuantity: 0,
    remainingQuantity: 60,
    lastWorkflowRequestId: 'req1',
    updatedAt: serverTimestamp(),
  });
  return batch.commit();
}

function collectBatch(actor = 'ngo1', opts = {}) {
  const batch = writeBatch(db(actor));
  batch.update(ref(actor, 'pickupRequests/req1'), {
    status: 'collected',
    collectedQuantity: opts.collectedQuantity ?? 40,
    collectedAt: nowTs(),
    ...(opts.handover === undefined
      ? {
          handover: {
            method: 'pickupCode',
            confirmedAt: nowTs(),
            confirmedById: 'ngo1',
            reason: '',
          },
        }
      : opts.handover
        ? { handover: opts.handover }
        : {}),
    updatedAt: serverTimestamp(),
  });
  batch.update(ref(actor, 'allocations/req1'), {
    status: 'collected',
    collectedQuantity: opts.collectedQuantity ?? 40,
    updatedAt: serverTimestamp(),
  });
  batch.update(ref(actor, 'donations/don1'), {
    status: 'partiallyCollected',
    allocatedQuantity: 40,
    reservedQuantity: 0,
    collectedQuantity: opts.collectedQuantity ?? 40,
    remainingQuantity: 60,
    lastWorkflowRequestId: 'req1',
    updatedAt: serverTimestamp(),
  });
  return batch.commit();
}

function deliverBatch(actor = 'ngo1', opts = {}) {
  const deliveredAt = nowTs();
  const batch = writeBatch(db(actor));
  batch.update(ref(actor, 'pickupRequests/req1'), {
    status: 'delivered',
    deliveredAt,
    distributedQuantity: 40,
    beneficiaryCount: 10,
    distributionNote: '',
    remainingAfterDistribution: 0,
    distributionException: null,
    updatedAt: serverTimestamp(),
  });
  if (!opts.omitRecord) {
    batch.set(ref(actor, 'distributionRecords/req1'), {
      donationId: 'don1',
      donorUid: 'donor1',
      ngoUid: 'ngo1',
      quantityDistributed: 40,
      quantityRemaining: 0,
      beneficiaryCount: 10,
      distributionAt: deliveredAt,
      exceptionReason: '',
      note: '',
      createdAt: serverTimestamp(),
      updatedAt: serverTimestamp(),
    });
  }
  if (!opts.omitAllocation) {
    batch.update(ref(actor, 'allocations/req1'), {
      status: 'delivered',
      updatedAt: serverTimestamp(),
    });
  }
  if (!opts.omitLock) {
    batch.update(ref(actor, 'activePickupRequests/don1_ngo1'), {
      status: 'released',
      updatedAt: serverTimestamp(),
    });
  }
  if (!opts.omitMarker) {
    batch.update(ref(actor, 'donationPrivate/don1/approvedNgos/ngo1'), {
      active: false,
      updatedAt: serverTimestamp(),
    });
  }
  batch.update(ref(actor, 'donations/don1'), {
    status: 'partiallyCollected',
    allocatedQuantity: 40,
    reservedQuantity: 0,
    collectedQuantity: 40,
    remainingQuantity: 60,
    lastWorkflowRequestId: 'req1',
    updatedAt: serverTimestamp(),
  });
  return batch.commit();
}

// ---- seeded workflow states ---------------------------------------
async function seedPending() {
  await reset(async (d) => {
    await setDoc(doc(d, 'pickupRequests/req1'), requestDoc());
    await setDoc(doc(d, 'activePickupRequests/don1_ngo1'), lockDoc());
  });
}
async function seedApproved() {
  await reset(async (d) => {
    await setDoc(doc(d, 'donations/don1'), approvedDonation());
    await setDoc(
      doc(d, 'pickupRequests/req1'),
      requestDoc({ status: 'approved' }),
    );
    await setDoc(doc(d, 'activePickupRequests/don1_ngo1'), lockDoc());
    await setDoc(doc(d, 'allocations/req1'), allocationDoc());
    await setDoc(doc(d, 'donationPrivate/don1/approvedNgos/ngo1'), markerDoc());
  });
}
async function seedScheduled(requestOverrides = {}, extra) {
  await reset(async (d) => {
    await setDoc(doc(d, 'donations/don1'), approvedDonation());
    await setDoc(
      doc(d, 'pickupRequests/req1'),
      requestDoc({
        status: 'scheduled',
        confirmedPickupTime: hours(6),
        ...requestOverrides,
      }),
    );
    await setDoc(doc(d, 'activePickupRequests/don1_ngo1'), lockDoc());
    await setDoc(doc(d, 'allocations/req1'), allocationDoc());
    await setDoc(doc(d, 'donationPrivate/don1'), donationPrivateDoc());
    await setDoc(doc(d, 'donationPrivate/don1/approvedNgos/ngo1'), markerDoc());
    await setDoc(doc(d, 'pickupRequestPrivate/req1'), codePrivateDoc());
    if (extra) await extra(d);
  });
}
async function seedCollected() {
  await reset(async (d) => {
    await setDoc(
      doc(d, 'donations/don1'),
      donationDoc({
        status: 'partiallyCollected',
        allocatedQuantity: 40,
        reservedQuantity: 0,
        collectedQuantity: 40,
        remainingQuantity: 60,
        lastWorkflowRequestId: 'req1',
      }),
    );
    await setDoc(
      doc(d, 'pickupRequests/req1'),
      requestDoc({
        status: 'collected',
        confirmedPickupTime: hours(-2),
        collectedQuantity: 40,
        collectedAt: hours(-1),
      }),
    );
    await setDoc(doc(d, 'activePickupRequests/don1_ngo1'), lockDoc());
    await setDoc(
      doc(d, 'allocations/req1'),
      allocationDoc({ status: 'collected', collectedQuantity: 40 }),
    );
    await setDoc(doc(d, 'donationPrivate/don1'), donationPrivateDoc());
    await setDoc(doc(d, 'donationPrivate/don1/approvedNgos/ngo1'), markerDoc());
  });
}

describe('full legitimate workflow', () => {
  it('create -> approve -> confirm -> attempt -> collect -> deliver', async () => {
    await assertSucceeds(createBatch());
    await assertSucceeds(approveBatch());
    await assertSucceeds(confirmBatch());
    // NGO records the code guess first; the code itself stays
    // unreadable to the NGO throughout.
    await assertFails(getDoc(ref('ngo1', 'pickupRequestPrivate/req1')));
    await assertSucceeds(
      setDoc(
        ref('ngo1', 'pickupCodeAttempts/req1'),
        attemptDoc({ updatedAt: serverTimestamp() }),
      ),
    );
    await assertSucceeds(collectBatch());
    await assertSucceeds(deliverBatch());
    // After delivery the marker is inactive: exact address and
    // private doc are no longer readable by the NGO.
    await assertFails(getDoc(ref('ngo1', 'donationPrivate/don1')));
  });

  it('donor handover fallback then collect without a code attempt', async () => {
    await seedScheduled();
    await assertSucceeds(
      upd('donor1', 'pickupRequests/req1', {
        handover: {
          method: 'donorConfirmed',
          confirmedAt: nowTs(),
          confirmedById: 'donor1',
          reason: 'Code unavailable',
        },
      }),
    );
    await assertSucceeds(collectBatch('ngo1', { handover: null }));
  });
});

describe('approve batch binding', () => {
  beforeEach(seedPending);
  it('approve without allocation is denied', async () => {
    await assertFails(approveBatch('donor1', { omitAllocation: true }));
  });
  it('approve without marker is denied', async () => {
    await assertFails(approveBatch('donor1', { omitMarker: true }));
  });
  it('approve with wrong counter delta is denied', async () => {
    await assertFails(
      approveBatch('donor1', {
        donation: { allocatedQuantity: 30, remainingQuantity: 70 },
      }),
    );
    await assertFails(
      approveBatch('donor1', { donation: { reservedQuantity: 0 } }),
    );
  });
  it('NGO / admin cannot run the approve batch', async () => {
    await assertFails(approveBatch('ngo1'));
    await assertFails(approveBatch('admin1'));
  });
  it('confirm without the private code document is denied', async () => {
    await seedApproved();
    await assertFails(confirmBatch('donor1', { omitCode: true }));
  });
});

describe('donation counter forgery', () => {
  beforeEach(seedPending);
  const forged = {
    status: 'partiallyReserved',
    allocatedQuantity: 40,
    reservedQuantity: 40,
    collectedQuantity: 0,
    remainingQuantity: 60,
  };
  it('standalone counter rewrite naming a non-transitioning request denied', async () => {
    await assertFails(
      upd('donor1', 'donations/don1', {
        ...forged,
        lastWorkflowRequestId: 'req1',
      }),
    );
  });
  it('standalone counter rewrite naming a nonexistent request denied', async () => {
    await assertFails(
      upd('donor1', 'donations/don1', {
        ...forged,
        lastWorkflowRequestId: 'reqNope',
      }),
    );
  });
  it('standalone counter rewrite with no named request denied', async () => {
    await assertFails(upd('donor1', 'donations/don1', forged));
  });
  it('NGO standalone counter rewrite denied', async () => {
    await assertFails(
      upd('ngo1', 'donations/don1', {
        ...forged,
        lastWorkflowRequestId: 'req1',
      }),
    );
  });
  it('counters cannot be inflated after approval either', async () => {
    await seedApproved();
    await assertFails(
      upd('donor1', 'donations/don1', {
        allocatedQuantity: 100,
        reservedQuantity: 100,
        remainingQuantity: 0,
        status: 'reserved',
        lastWorkflowRequestId: 'req1',
      }),
    );
  });
});

describe('forged handover / collect binding', () => {
  it('NGO cannot forge a donorConfirmed handover', async () => {
    await seedScheduled();
    await assertFails(
      upd('ngo1', 'pickupRequests/req1', {
        handover: {
          method: 'donorConfirmed',
          confirmedAt: nowTs(),
          confirmedById: 'donor1',
          reason: 'Trust me',
        },
      }),
    );
  });
  it('collect with a same-batch forged handover is denied', async () => {
    await seedScheduled();
    await assertFails(
      collectBatch('ngo1', {
        handover: {
          method: 'donorConfirmed',
          confirmedAt: nowTs(),
          confirmedById: 'donor1',
          reason: 'Trust me',
        },
      }),
    );
  });
  it('collect with no attempt and no handover is denied', async () => {
    await seedScheduled();
    await assertFails(collectBatch());
  });
  it('collect with a wrong code attempt is denied', async () => {
    await seedScheduled({}, async (d) => {
      await setDoc(
        doc(d, 'pickupCodeAttempts/req1'),
        attemptDoc({ attemptedCode: '999999' }),
      );
    });
    await assertFails(collectBatch());
  });
  it('collect quantity above requested is denied', async () => {
    await seedScheduled({}, async (d) => {
      await setDoc(doc(d, 'pickupCodeAttempts/req1'), attemptDoc());
    });
    await assertFails(collectBatch('ngo1', { collectedQuantity: 41 }));
  });
  it('donor / admin cannot collect', async () => {
    await seedScheduled({}, async (d) => {
      await setDoc(doc(d, 'pickupCodeAttempts/req1'), attemptDoc());
    });
    await assertFails(collectBatch('donor1'));
    await assertFails(collectBatch('admin1'));
  });
});

describe('deliver cleanup binding', () => {
  beforeEach(seedCollected);
  it('deliver without lock release is denied', async () => {
    await assertFails(deliverBatch('ngo1', { omitLock: true }));
  });
  it('deliver without marker deactivation is denied', async () => {
    await assertFails(deliverBatch('ngo1', { omitMarker: true }));
  });
  it('deliver without distribution record is denied', async () => {
    await assertFails(deliverBatch('ngo1', { omitRecord: true }));
  });
  it('deliver without allocation transition is denied', async () => {
    await assertFails(deliverBatch('ngo1', { omitAllocation: true }));
  });
  it('donor / admin cannot deliver', async () => {
    await assertFails(deliverBatch('donor1'));
    await assertFails(deliverBatch('admin1'));
  });
});

describe('terminal transition cleanup binding', () => {
  function cancelBatch(actor, opts = {}) {
    const batch = writeBatch(db(actor));
    batch.update(ref(actor, 'pickupRequests/req1'), {
      status: 'cancelled',
      reason: 'Cannot proceed',
      updatedAt: serverTimestamp(),
    });
    if (!opts.omitLock) {
      batch.update(ref(actor, 'activePickupRequests/don1_ngo1'), {
        status: 'released',
        updatedAt: serverTimestamp(),
      });
    }
    if (!opts.omitAllocation) {
      batch.update(ref(actor, 'allocations/req1'), {
        status: 'released',
        updatedAt: serverTimestamp(),
      });
    }
    if (!opts.omitMarker) {
      batch.update(ref(actor, 'donationPrivate/don1/approvedNgos/ngo1'), {
        active: false,
        updatedAt: serverTimestamp(),
      });
    }
    batch.update(ref(actor, 'donations/don1'), {
      status: 'available',
      allocatedQuantity: 0,
      reservedQuantity: 0,
      collectedQuantity: 0,
      remainingQuantity: 100,
      lastWorkflowRequestId: 'req1',
      updatedAt: serverTimestamp(),
    });
    return batch.commit();
  }
  beforeEach(seedApproved);
  it('participant cancel with full cleanup succeeds', async () => {
    await assertSucceeds(cancelBatch('ngo1'));
  });
  it('cancel without lock release is denied', async () => {
    await assertFails(cancelBatch('ngo1', { omitLock: true }));
  });
  it('cancel without marker deactivation is denied', async () => {
    await assertFails(cancelBatch('ngo1', { omitMarker: true }));
  });
  it('cancel without allocation release is denied', async () => {
    await assertFails(cancelBatch('donor1', { omitAllocation: true }));
  });
  it('reject pending without lock release is denied; with it succeeds', async () => {
    await seedPending();
    await assertFails(
      upd('donor1', 'pickupRequests/req1', {
        status: 'rejected',
        reason: 'Not suitable',
      }),
    );
    const batch = writeBatch(db('donor1'));
    batch.update(ref('donor1', 'pickupRequests/req1'), {
      status: 'rejected',
      reason: 'Not suitable',
      updatedAt: serverTimestamp(),
    });
    batch.update(ref('donor1', 'activePickupRequests/don1_ngo1'), {
      status: 'released',
      updatedAt: serverTimestamp(),
    });
    await assertSucceeds(batch.commit());
  });
  it('withdraw pending without lock release is denied', async () => {
    await seedPending();
    await assertFails(
      upd('ngo1', 'pickupRequests/req1', {
        status: 'cancelled',
        reason: 'Changed plans',
      }),
    );
  });
  it('expire without cleanup is denied', async () => {
    await reset(async (d) => {
      await setDoc(
        doc(d, 'donations/don1'),
        approvedDonation({ safeUseDeadline: hours(-1), pickupEnd: hours(-2) }),
      );
      await setDoc(
        doc(d, 'pickupRequests/req1'),
        requestDoc({ status: 'approved' }),
      );
      await setDoc(doc(d, 'activePickupRequests/don1_ngo1'), lockDoc());
      await setDoc(doc(d, 'allocations/req1'), allocationDoc());
      await setDoc(
        doc(d, 'donationPrivate/don1/approvedNgos/ngo1'),
        markerDoc(),
      );
    });
    await assertFails(
      upd('ngo1', 'pickupRequests/req1', {
        status: 'expired',
        reason: 'Deadline passed',
        expiredAt: nowTs(),
      }),
    );
  });
});

describe('dispute open / admin close', () => {
  beforeEach(async () => seedScheduled());
  it('participant opens dispute; admin restores interrupted status', async () => {
    await assertSucceeds(
      upd('ngo1', 'pickupRequests/req1', {
        status: 'disputed',
        statusBeforeDispute: 'scheduled',
      }),
    );
    await assertSucceeds(
      upd('admin1', 'pickupRequests/req1', {
        status: 'scheduled',
        statusBeforeDispute: null,
      }),
    );
  });
  it('admin dispute-cancel without cleanup is denied', async () => {
    await seedDoc(
      'pickupRequests/req1',
      requestDoc({
        status: 'disputed',
        statusBeforeDispute: 'scheduled',
        confirmedPickupTime: hours(6),
      }),
    );
    await assertFails(
      upd('admin1', 'pickupRequests/req1', {
        status: 'cancelled',
        reason: 'Upheld',
        statusBeforeDispute: null,
      }),
    );
  });
  it('admin dispute-cancel with full cleanup succeeds', async () => {
    await seedDoc(
      'pickupRequests/req1',
      requestDoc({
        status: 'disputed',
        statusBeforeDispute: 'scheduled',
        confirmedPickupTime: hours(6),
      }),
    );
    const batch = writeBatch(db('admin1'));
    batch.update(ref('admin1', 'pickupRequests/req1'), {
      status: 'cancelled',
      reason: 'Upheld',
      statusBeforeDispute: null,
      updatedAt: serverTimestamp(),
    });
    batch.update(ref('admin1', 'activePickupRequests/don1_ngo1'), {
      status: 'released',
      updatedAt: serverTimestamp(),
    });
    batch.update(ref('admin1', 'allocations/req1'), {
      status: 'released',
      updatedAt: serverTimestamp(),
    });
    batch.update(ref('admin1', 'donationPrivate/don1/approvedNgos/ngo1'), {
      active: false,
      updatedAt: serverTimestamp(),
    });
    batch.update(ref('admin1', 'donations/don1'), {
      status: 'available',
      allocatedQuantity: 0,
      reservedQuantity: 0,
      collectedQuantity: 0,
      remainingQuantity: 100,
      lastWorkflowRequestId: 'req1',
      updatedAt: serverTimestamp(),
    });
    await assertSucceeds(batch.commit());
  });
  it('workflow documents still cannot be deleted mid-dispute', async () => {
    await assertFails(deleteDoc(ref('admin1', 'pickupRequests/req1')));
  });
});
