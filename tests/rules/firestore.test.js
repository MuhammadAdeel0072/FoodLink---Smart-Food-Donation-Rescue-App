// Firestore rules tests: profiles/trusted fields, donation
// create/read model, pickup-request creation eligibility, pickup
// code privacy/attempts, events, notifications, Admin
// monitoring/moderation limits, distribution records, server-only
// collections and delete denial. Full workflow batches live in
// workflow.test.js.

import { describe, it, before, after, beforeEach } from 'node:test';
import { assertFails, assertSucceeds } from '@firebase/rules-unit-testing';
import {
  collection,
  deleteDoc,
  doc,
  getDoc,
  getDocs,
  query,
  setDoc,
  updateDoc,
  where,
  writeBatch,
} from 'firebase/firestore';
import {
  allocationDoc,
  approvedDonation,
  attemptDoc,
  cleanupEnv,
  codePrivateDoc,
  db,
  donationCreate,
  donationDoc,
  donationPrivateDoc,
  hours,
  days,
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

// NGO request-creation batch: request + duplicate lock together.
function requestBatch(actor, reqId, reqOverrides = {}, lockOverrides = {}) {
  const batch = writeBatch(db(actor));
  const req = requestCreate(reqOverrides);
  batch.set(ref(actor, `pickupRequests/${reqId}`), req);
  batch.set(
    ref(actor, `activePickupRequests/${req.donationId}_${actor}`),
    lockDoc({
      donationId: req.donationId,
      donorUid: req.donorUid,
      ngoUid: actor,
      requestId: reqId,
      createdAt: serverTimestamp(),
      updatedAt: serverTimestamp(),
      ...lockOverrides,
    }),
  );
  return batch.commit();
}

describe('guest reads: no existence oracle', () => {
  const paths = [
    'users/donor1', 'users/nope',
    'ngoProfiles/ngo1', 'ngoProfiles/nope',
    'donations/don1', 'donations/nope',
    'donationPrivate/don1', 'donationPrivate/nope',
    'pickupRequests/req1', 'pickupRequests/nope',
    'pickupRequestPrivate/req1', 'pickupRequestPrivate/nope',
    'activePickupRequests/don1_ngo1', 'activePickupRequests/nope',
    'allocations/req1', 'allocations/nope',
    'pickupCodeAttempts/req1', 'pickupCodeAttempts/nope',
    'pickupEvents/ev1', 'pickupEvents/nope',
    'notifications/n1', 'notifications/nope',
    'distributionRecords/req1', 'distributionRecords/nope',
    'auditLogs/a1', 'auditLogs/nope',
    'ngoVerifications/v1', 'ngoVerifications/nope',
    'unknownCollection/x1',
  ];
  beforeEach(async () =>
    reset(async (d) => {
      await setDoc(doc(d, 'donationPrivate/don1'), donationPrivateDoc());
      await setDoc(doc(d, 'pickupRequests/req1'), requestDoc());
      await setDoc(doc(d, 'pickupRequestPrivate/req1'), codePrivateDoc());
      await setDoc(doc(d, 'activePickupRequests/don1_ngo1'), lockDoc());
      await setDoc(doc(d, 'allocations/req1'), allocationDoc());
      await setDoc(doc(d, 'pickupCodeAttempts/req1'), attemptDoc());
      await setDoc(doc(d, 'auditLogs/a1'), { action: 'x' });
      await setDoc(doc(d, 'ngoVerifications/v1'), { ngoUid: 'ngo1' });
      await setDoc(doc(d, 'pickupEvents/ev1'), {
        donorUid: 'donor1', ngoUid: 'ngo1',
      });
      await setDoc(doc(d, 'notifications/n1'), { recipientUid: 'donor1' });
      await setDoc(doc(d, 'distributionRecords/req1'), {
        donorUid: 'donor1', ngoUid: 'ngo1',
      });
    }),
  );
  for (const path of paths) {
    it(`guest cannot read ${path}`, async () => {
      await assertFails(getDoc(ref('guest', path)));
    });
  }
  it('guest cannot list donations', async () => {
    await assertFails(getDocs(collection(db('guest'), 'donations')));
  });
  it('guest cannot create a user shell', async () => {
    await assertFails(
      setDoc(ref('guest', 'users/guest1'), { displayName: 'G' }),
    );
  });
  // Characterisation: signed-in users CAN distinguish missing from
  // forbidden (resource == null branches require only sign-in).
  // That is what the app existence checks rely on; guests cannot.
  it('signed-in read of a nonexistent user succeeds (null snapshot)', async () => {
    const snap = await assertSucceeds(getDoc(ref('donor2', 'users/nope')));
    if (snap.exists()) throw new Error('expected nonexistent snapshot');
  });
});

describe('trusted fields cannot be self-written', () => {
  it('shell user cannot self-promote to Admin', async () => {
    await assertFails(upd('shellUser', 'users/shellUser', { role: 'Admin' }));
  });
  it('donor cannot change own role', async () => {
    await assertFails(upd('donor1', 'users/donor1', { role: 'NGO' }));
  });
  it('donor cannot change own accountStatus', async () => {
    await assertFails(
      upd('donorSuspended', 'users/donorSuspended', {
        accountStatus: 'active',
      }),
    );
  });
  it('NGO cannot set own emailVerified mirror', async () => {
    await assertFails(
      upd('ngoNoEmail', 'users/ngoNoEmail', { emailVerified: true }),
    );
  });
  it('owner can update client-owned profile fields', async () => {
    await assertSucceeds(
      upd('donor1', 'users/donor1', { displayName: 'Donor Uno' }),
    );
  });
  it('user cannot update another user', async () => {
    await assertFails(
      upd('donor2', 'users/donor1', { displayName: 'Hijack' }),
    );
  });
  it('admin cannot write user roles from the client', async () => {
    await assertFails(upd('admin1', 'users/donor1', { role: 'Admin' }));
  });
  const shell = (overrides = {}) => ({
    displayName: 'New User',
    phone: '',
    email: 'newUser@example.com',
    donorType: 'Household',
    createdAt: serverTimestamp(),
    updatedAt: serverTimestamp(),
    ...overrides,
  });
  it('new user can create a client-only shell', async () => {
    await assertSucceeds(setDoc(ref('newUser', 'users/newUser'), shell()));
  });
  it('shell create with a trusted role key is denied', async () => {
    await assertFails(
      setDoc(ref('newUser', 'users/newUser'), shell({ role: 'Admin' })),
    );
  });
  it('shell create with mismatched email is denied', async () => {
    await assertFails(
      setDoc(
        ref('newUser', 'users/newUser'),
        shell({ email: 'someone-else@example.com' }),
      ),
    );
  });
  it('NGO cannot self-verify its profile', async () => {
    await assertFails(
      upd('ngoUnverified', 'ngoProfiles/ngoUnverified', {
        verificationStatus: 'verified',
      }),
    );
  });
  it('profile create carrying verificationStatus is denied', async () => {
    await assertFails(
      setDoc(ref('unprovisioned', 'ngoProfiles/unprovisioned'), {
        organizationName: 'Org',
        verificationStatus: 'verified',
        updatedAt: serverTimestamp(),
      }),
    );
  });
  it('NGO can update client-owned profile fields', async () => {
    await assertSucceeds(
      upd('ngo1', 'ngoProfiles/ngo1', { organizationName: 'NGO Uno' }),
    );
  });
  it('a trusted Donor cannot create an NGO profile shell', async () => {
    await assertFails(
      setDoc(ref('donor1', 'ngoProfiles/donor1'), {
        organizationName: 'Org',
        updatedAt: serverTimestamp(),
      }),
    );
  });
});

describe('donation create', () => {
  it('active trusted Donor creates as self', async () => {
    await assertSucceeds(
      setDoc(ref('donor1', 'donations/donNew'), donationCreate('donNew')),
    );
  });
  it('valid own imageRefs are accepted', async () => {
    await assertSucceeds(
      setDoc(
        ref('donor1', 'donations/donNew'),
        donationCreate('donNew', {
          imageRefs: ['donations/donor1/donNew/images/a.jpg'],
        }),
      ),
    );
  });
  for (const actor of [
    'ngo1', 'admin1', 'donorSuspended', 'unprovisioned', 'shellUser',
  ]) {
    it(`${actor} cannot create a donation`, async () => {
      await assertFails(
        setDoc(
          ref(actor, 'donations/donNew'),
          donationCreate('donNew', {
            donorUid: actor,
            donorName:
              actor === 'ngo1' ? 'NGO One'
              : actor === 'admin1' ? 'Admin One'
              : actor === 'donorSuspended' ? 'Donor Suspended'
              : actor === 'shellUser' ? 'Shell User' : '',
          }),
        ),
      );
    });
  }
  it('donor cannot create in another donor name', async () => {
    await assertFails(
      setDoc(
        ref('donor1', 'donations/donNew'),
        donationCreate('donNew', {
          donorUid: 'donor2',
          donorName: 'Donor Two',
        }),
      ),
    );
  });
  it('donorName must match the trusted displayName', async () => {
    await assertFails(
      setDoc(
        ref('donor1', 'donations/donNew'),
        donationCreate('donNew', { donorName: 'Forged Name' }),
      ),
    );
  });
  it('cannot create directly in a workflow status', async () => {
    await assertFails(
      setDoc(
        ref('donor1', 'donations/donNew'),
        donationCreate('donNew', { status: 'reserved' }),
      ),
    );
  });
  it('cannot create with pre-filled counters', async () => {
    await assertFails(
      setDoc(
        ref('donor1', 'donations/donNew'),
        donationCreate('donNew', {
          allocatedQuantity: 40,
          reservedQuantity: 40,
          remainingQuantity: 60,
        }),
      ),
    );
  });
  it('foreign imageRef path is denied', async () => {
    await assertFails(
      setDoc(
        ref('donor1', 'donations/donNew'),
        donationCreate('donNew', {
          imageRefs: ['donations/donor2/donNew/images/a.jpg'],
        }),
      ),
    );
  });
  it('imageRef for another donation is denied', async () => {
    await assertFails(
      setDoc(
        ref('donor1', 'donations/donNew'),
        donationCreate('donNew', {
          imageRefs: ['donations/donor1/donOther/images/a.jpg'],
        }),
      ),
    );
  });
  it('more than 5 imageRefs is denied', async () => {
    await assertFails(
      setDoc(
        ref('donor1', 'donations/donNew'),
        donationCreate('donNew', {
          imageRefs: [1, 2, 3, 4, 5, 6].map(
            (n) => `donations/donor1/donNew/images/${n}.jpg`,
          ),
        }),
      ),
    );
  });
  it('imageRef URL / wrong extension is denied', async () => {
    await assertFails(
      setDoc(
        ref('donor1', 'donations/donNew'),
        donationCreate('donNew', {
          imageRefs: ['https://example.com/a.jpg'],
        }),
      ),
    );
    await assertFails(
      setDoc(
        ref('donor1', 'donations/donNew'),
        donationCreate('donNew', {
          imageRefs: ['donations/donor1/donNew/images/a.gif'],
        }),
      ),
    );
  });
  it('past safe-use deadline is denied', async () => {
    await assertFails(
      setDoc(
        ref('donor1', 'donations/donNew'),
        donationCreate('donNew', { safeUseDeadline: hours(-1) }),
      ),
    );
  });
  it('missing declaration is denied', async () => {
    await assertFails(
      setDoc(
        ref('donor1', 'donations/donNew'),
        donationCreate('donNew', { declarationAccepted: false }),
      ),
    );
  });
  it('exact address key on the public donation is denied', async () => {
    await assertFails(
      setDoc(
        ref('donor1', 'donations/donNew'),
        donationCreate('donNew', { exactAddress: '1 Exact Street' }),
      ),
    );
  });
});

describe('donation read model', () => {
  it('owner and admin (claim + active doc) can read', async () => {
    await assertSucceeds(getDoc(ref('donor1', 'donations/don1')));
    await assertSucceeds(getDoc(ref('admin1', 'donations/don1')));
  });
  it('another donor cannot read', async () => {
    await assertFails(getDoc(ref('donor2', 'donations/don1')));
  });
  it('admin doc without claim cannot read a closed donation', async () => {
    await seedDoc('donations/don1', donationDoc({ status: 'draft' }));
    await assertFails(getDoc(ref('adminNoClaim', 'donations/don1')));
  });
  it('admin claim without trusted Admin doc cannot read', async () => {
    await seedDoc('donations/don1', donationDoc({ status: 'draft' }));
    await assertFails(getDoc(ref('adminClaimOnly', 'donations/don1')));
  });
  it('suspended admin cannot read despite claim', async () => {
    await seedDoc('donations/don1', donationDoc({ status: 'draft' }));
    await assertFails(getDoc(ref('adminSuspended', 'donations/don1')));
  });
  it('verified NGO can read an open listing', async () => {
    await assertSucceeds(getDoc(ref('ngo1', 'donations/don1')));
  });
  it('unverified / suspended NGO cannot read an open listing', async () => {
    await assertFails(getDoc(ref('ngoUnverified', 'donations/don1')));
    await assertFails(getDoc(ref('ngoSuspended', 'donations/don1')));
  });
  it('verified NGO cannot read draft or underReview listings', async () => {
    await seedDoc('donations/don1', donationDoc({ status: 'draft' }));
    await assertFails(getDoc(ref('ngo1', 'donations/don1')));
    await seedDoc(
      'donations/don1',
      donationDoc({ status: 'underReview', statusBeforeReview: 'available' }),
    );
    await assertFails(getDoc(ref('ngo1', 'donations/don1')));
  });
  const closed = () =>
    donationDoc({
      status: 'reserved',
      allocatedQuantity: 100,
      reservedQuantity: 100,
      remainingQuantity: 0,
    });
  it('verified NGO without a lock cannot read a closed listing', async () => {
    await seedDoc('donations/don1', closed());
    await assertFails(getDoc(ref('ngo1', 'donations/don1')));
  });
  it('verified NGO with an active lock can read a closed listing', async () => {
    await reset(async (d) => {
      await setDoc(doc(d, 'donations/don1'), closed());
      await setDoc(doc(d, 'activePickupRequests/don1_ngo1'), lockDoc());
    });
    await assertSucceeds(getDoc(ref('ngo1', 'donations/don1')));
  });
  it('released lock grants no read on a closed listing', async () => {
    await reset(async (d) => {
      await setDoc(doc(d, 'donations/don1'), closed());
      await setDoc(
        doc(d, 'activePickupRequests/don1_ngo1'),
        lockDoc({ status: 'released' }),
      );
    });
    await assertFails(getDoc(ref('ngo1', 'donations/don1')));
  });
  it("another NGO's lock grants no read", async () => {
    await reset(async (d) => {
      await setDoc(doc(d, 'donations/don1'), closed());
      await setDoc(
        doc(d, 'activePickupRequests/don1_ngo2'),
        lockDoc({ ngoUid: 'ngo2' }),
      );
    });
    await assertFails(getDoc(ref('ngo1', 'donations/don1')));
  });
  it('verified NGO can query open listings by status', async () => {
    await assertSucceeds(
      getDocs(
        query(
          collection(db('ngo1'), 'donations'),
          where('status', '==', 'available'),
        ),
      ),
    );
  });
  it('verified NGO unfiltered donation query is denied', async () => {
    await assertFails(getDocs(collection(db('ngo1'), 'donations')));
  });
});

describe('donationPrivate read model', () => {
  beforeEach(async () =>
    seedDoc('donationPrivate/don1', donationPrivateDoc()),
  );
  it('owner and admin can read the exact address', async () => {
    await assertSucceeds(getDoc(ref('donor1', 'donationPrivate/don1')));
    await assertSucceeds(getDoc(ref('admin1', 'donationPrivate/don1')));
  });
  it('NGO without a marker cannot read', async () => {
    await assertFails(getDoc(ref('ngo1', 'donationPrivate/don1')));
  });
  it('NGO with an active marker can read', async () => {
    await seedDoc('donationPrivate/don1/approvedNgos/ngo1', markerDoc());
    await assertSucceeds(getDoc(ref('ngo1', 'donationPrivate/don1')));
  });
  it('inactive marker grants no read', async () => {
    await seedDoc(
      'donationPrivate/don1/approvedNgos/ngo1',
      markerDoc({ active: false }),
    );
    await assertFails(getDoc(ref('ngo1', 'donationPrivate/don1')));
  });
  it('unverified NGO with a marker still cannot read', async () => {
    await seedDoc(
      'donationPrivate/don1/approvedNgos/ngoUnverified',
      markerDoc(),
    );
    await assertFails(getDoc(ref('ngoUnverified', 'donationPrivate/don1')));
  });
  it('another donor cannot read', async () => {
    await assertFails(getDoc(ref('donor2', 'donationPrivate/don1')));
  });
});

describe('pickup request create eligibility', () => {
  it('verified NGO with verified email creates request + lock', async () => {
    await assertSucceeds(requestBatch('ngo1', 'reqNew'));
  });
  for (const actor of [
    'ngoUnverified', 'ngoSuspended', 'ngoNoEmail',
    'donor1', 'admin1', 'unprovisioned',
  ]) {
    it(`${actor} cannot create a pickup request`, async () => {
      await assertFails(
        requestBatch(actor, 'reqNew', {
          ngoUid: actor,
          ngoName:
            actor === 'ngoUnverified' ? 'NGO Unverified'
            : actor === 'ngoSuspended' ? 'NGO Suspended'
            : actor === 'ngoNoEmail' ? 'NGO No Email'
            : actor === 'donor1' ? 'Donor One'
            : actor === 'admin1' ? 'Admin One' : 'Nobody',
        }),
      );
    });
  }
  it('self-request on own donation is denied', async () => {
    await seedDoc(
      'donations/donSelf',
      donationDoc({ donorUid: 'ngo1', donorName: 'NGO One' }),
    );
    await assertFails(
      requestBatch('ngo1', 'reqNew', {
        donationId: 'donSelf',
        donorUid: 'ngo1',
      }),
    );
  });
  it('non-divisible lot: partial quantity denied, whole lot allowed', async () => {
    await seedDoc('donations/donLot', donationDoc({ divisible: false }));
    await assertFails(
      requestBatch('ngo1', 'reqLot', {
        donationId: 'donLot',
        requestedQuantity: 40,
      }),
    );
    await assertSucceeds(
      requestBatch('ngo1', 'reqLot', {
        donationId: 'donLot',
        requestedQuantity: 100,
      }),
    );
  });
  it('proposed time outside the pickup window is denied', async () => {
    await assertFails(
      requestBatch('ngo1', 'reqNew', { proposedPickupTime: hours(-2) }),
    );
    await assertFails(
      requestBatch('ngo1', 'reqNew', { proposedPickupTime: days(2.5) }),
    );
  });
  it('proposed time after the safe-use deadline is denied', async () => {
    await assertFails(
      requestBatch('ngo1', 'reqNew', { proposedPickupTime: days(4) }),
    );
  });
  it('quantity above remaining / zero quantity is denied', async () => {
    await assertFails(
      requestBatch('ngo1', 'reqNew', { requestedQuantity: 101 }),
    );
    await assertFails(
      requestBatch('ngo1', 'reqNew', { requestedQuantity: 0 }),
    );
  });
  it('mismatched donorUid / donationName / ngoName / unit denied', async () => {
    await assertFails(requestBatch('ngo1', 'reqNew', { donorUid: 'donor2' }));
    await assertFails(
      requestBatch('ngo1', 'reqNew', { donationName: 'Cake' }),
    );
    await assertFails(requestBatch('ngo1', 'reqNew', { ngoName: 'Forged' }));
    await assertFails(requestBatch('ngo1', 'reqNew', { unit: 'kg' }));
  });
  it('cannot create pre-approved or with a confirmed time', async () => {
    await assertFails(requestBatch('ngo1', 'reqNew', { status: 'approved' }));
    await assertFails(
      requestBatch('ngo1', 'reqNew', { confirmedPickupTime: hours(6) }),
    );
  });
  it('pickupCode key on the request is denied', async () => {
    await assertFails(
      requestBatch('ngo1', 'reqNew', { pickupCode: '123456' }),
    );
  });
  it('request without its lock in the same batch is denied', async () => {
    await assertFails(
      setDoc(ref('ngo1', 'pickupRequests/reqNew'), requestCreate()),
    );
  });
  it('lock naming a different request is denied', async () => {
    await assertFails(
      requestBatch('ngo1', 'reqNew', {}, { requestId: 'reqOther' }),
    );
  });
  it('request on a closed or past-deadline donation is denied', async () => {
    await seedDoc('donations/don1', donationDoc({ status: 'cancelled' }));
    await assertFails(requestBatch('ngo1', 'reqNew'));
    await seedDoc(
      'donations/don1',
      donationDoc({ safeUseDeadline: hours(-1), pickupEnd: hours(-2) }),
    );
    await assertFails(requestBatch('ngo1', 'reqNew'));
  });
  it('second active request for same NGO + donation is denied', async () => {
    await reset(async (d) => {
      await setDoc(doc(d, 'pickupRequests/req1'), requestDoc());
      await setDoc(doc(d, 'activePickupRequests/don1_ngo1'), lockDoc());
    });
    // Batch tries to swap the active lock to the new request.
    await assertFails(requestBatch('ngo1', 'req2'));
    // Request alone (no lock write) is denied too.
    await assertFails(
      setDoc(ref('ngo1', 'pickupRequests/req2'), requestCreate()),
    );
  });
});

describe('duplicate lock cannot be released early', () => {
  beforeEach(async () =>
    reset(async (d) => {
      await setDoc(doc(d, 'pickupRequests/req1'), requestDoc());
      await setDoc(doc(d, 'activePickupRequests/don1_ngo1'), lockDoc());
    }),
  );
  for (const actor of ['ngo1', 'donor1', 'admin1']) {
    it(`${actor} cannot release the lock while request is pending`, async () => {
      await assertFails(
        upd(actor, 'activePickupRequests/don1_ngo1', {
          status: 'released',
        }),
      );
    });
  }
  it('lock requestId cannot be swapped while active', async () => {
    await assertFails(
      upd('ngo1', 'activePickupRequests/don1_ngo1', {
        requestId: 'reqOther',
      }),
    );
  });
});

describe('pickup code privacy and attempts', () => {
  const scheduled = (d) =>
    setDoc(
      doc(d, 'pickupRequests/req1'),
      requestDoc({ status: 'scheduled', confirmedPickupTime: hours(6) }),
    );
  beforeEach(async () =>
    reset(async (d) => {
      await scheduled(d);
      await setDoc(doc(d, 'pickupRequestPrivate/req1'), codePrivateDoc());
    }),
  );
  it('NGO can never read the pickup code; donor/admin can', async () => {
    await assertFails(getDoc(ref('ngo1', 'pickupRequestPrivate/req1')));
    await assertSucceeds(getDoc(ref('donor1', 'pickupRequestPrivate/req1')));
    await assertSucceeds(getDoc(ref('admin1', 'pickupRequestPrivate/req1')));
    await assertFails(getDoc(ref('donor2', 'pickupRequestPrivate/req1')));
  });
  const attempt = (overrides = {}) =>
    attemptDoc({ updatedAt: serverTimestamp(), ...overrides });
  it('NGO first attempt (count 1) while scheduled succeeds', async () => {
    await assertSucceeds(
      setDoc(ref('ngo1', 'pickupCodeAttempts/req1'), attempt()),
    );
  });
  it('first attempt with count other than 1 is denied', async () => {
    await assertFails(
      setDoc(
        ref('ngo1', 'pickupCodeAttempts/req1'),
        attempt({ attemptCount: 2 }),
      ),
    );
  });
  it('another NGO / the donor cannot record attempts', async () => {
    await assertFails(
      setDoc(
        ref('ngo2', 'pickupCodeAttempts/req1'),
        attempt({ ngoUid: 'ngo2' }),
      ),
    );
    await assertFails(
      setDoc(ref('donor1', 'pickupCodeAttempts/req1'), attempt()),
    );
  });
  it('attempt increments by exactly 1 up to the cap of 5', async () => {
    await seedDoc('pickupCodeAttempts/req1', attemptDoc({ attemptCount: 4 }));
    await assertSucceeds(
      upd('ngo1', 'pickupCodeAttempts/req1', {
        attemptedCode: '654321',
        attemptCount: 5,
      }),
    );
  });
  it('attempt jump, reset, and exceeding 5 are denied', async () => {
    await seedDoc('pickupCodeAttempts/req1', attemptDoc({ attemptCount: 1 }));
    await assertFails(
      upd('ngo1', 'pickupCodeAttempts/req1', { attemptCount: 3 }),
    );
    await seedDoc('pickupCodeAttempts/req1', attemptDoc({ attemptCount: 5 }));
    await assertFails(
      upd('ngo1', 'pickupCodeAttempts/req1', { attemptCount: 6 }),
    );
    await assertFails(
      upd('ngo1', 'pickupCodeAttempts/req1', { attemptCount: 1 }),
    );
  });
  for (const status of ['pending', 'approved', 'collected', 'delivered']) {
    it(`attempts denied while request is ${status}`, async () => {
      await seedDoc(
        'pickupRequests/req1',
        requestDoc({ status, confirmedPickupTime: hours(6) }),
      );
      await assertFails(
        setDoc(ref('ngo1', 'pickupCodeAttempts/req1'), attempt()),
      );
    });
  }
  it('donor cannot rotate the code or reset failed attempts', async () => {
    await seedDoc(
      'pickupRequestPrivate/req1',
      codePrivateDoc({ failedCodeAttempts: 5 }),
    );
    await assertFails(
      upd('donor1', 'pickupRequestPrivate/req1', { pickupCode: '999999' }),
    );
    await assertFails(
      upd('donor1', 'pickupRequestPrivate/req1', { failedCodeAttempts: 0 }),
    );
  });
  it('donor can update instructions only; NGO cannot write private doc', async () => {
    await assertSucceeds(
      upd('donor1', 'pickupRequestPrivate/req1', {
        pickupInstructions: 'Side gate',
      }),
    );
    await assertFails(
      upd('ngo1', 'pickupRequestPrivate/req1', {
        pickupInstructions: 'Forged',
      }),
    );
  });
});

describe('pickup events: no impersonation', () => {
  beforeEach(async () =>
    reset(async (d) => {
      await setDoc(doc(d, 'pickupRequests/req1'), requestDoc());
      await setDoc(doc(d, 'activePickupRequests/don1_ngo1'), lockDoc());
    }),
  );
  const event = (overrides = {}) => ({
    donationId: 'don1',
    requestId: 'req1',
    donorUid: 'donor1',
    ngoUid: 'ngo1',
    actorUid: 'donor1',
    actorRole: 'Donor',
    actorName: 'Donor One',
    eventType: 'requestReceived',
    description: 'Request received',
    fromStatus: '',
    toStatus: '',
    requestFromStatus: '',
    requestToStatus: 'pending',
    reason: '',
    quantity: null,
    eventAt: serverTimestamp(),
    ...overrides,
  });
  it('participant donor / NGO events succeed', async () => {
    await assertSucceeds(setDoc(ref('donor1', 'pickupEvents/ev1'), event()));
    await assertSucceeds(
      setDoc(
        ref('ngo1', 'pickupEvents/ev2'),
        event({ actorUid: 'ngo1', actorRole: 'NGO', actorName: 'NGO One' }),
      ),
    );
  });
  it('System impersonation is denied', async () => {
    await assertFails(
      setDoc(
        ref('donor1', 'pickupEvents/ev1'),
        event({ actorRole: 'System', actorName: 'FoodLink' }),
      ),
    );
    await assertFails(
      setDoc(
        ref('ngo1', 'pickupEvents/ev1'),
        event({
          actorUid: 'ngo1',
          actorRole: 'System',
          actorName: 'FoodLink',
          eventType: 'requestExpired',
        }),
      ),
    );
  });
  it('actor role must match the trusted role', async () => {
    await assertFails(
      setDoc(ref('donor1', 'pickupEvents/ev1'), event({ actorRole: 'NGO' })),
    );
    await assertFails(
      setDoc(
        ref('ngo1', 'pickupEvents/ev1'),
        event({ actorUid: 'ngo1', actorRole: 'Admin', actorName: 'NGO One' }),
      ),
    );
  });
  it('unrelated donor cannot write events for the request', async () => {
    await assertFails(
      setDoc(
        ref('donor2', 'pickupEvents/ev1'),
        event({ actorUid: 'donor2', donorUid: 'donor2' }),
      ),
    );
  });
  it('events are append-only', async () => {
    await seedDoc('pickupEvents/ev1', event({ eventAt: hours(-1) }));
    await assertFails(upd('donor1', 'pickupEvents/ev1', { description: 'x' }));
    await assertFails(deleteDoc(ref('admin1', 'pickupEvents/ev1')));
  });
});

describe('notifications: no spam', () => {
  beforeEach(async () =>
    reset(async (d) => {
      await setDoc(doc(d, 'pickupRequests/req1'), requestDoc());
      await setDoc(doc(d, 'activePickupRequests/don1_ngo1'), lockDoc());
    }),
  );
  const note = (overrides = {}) => ({
    recipientUid: 'donor1',
    recipientRole: null,
    actorUid: 'ngo1',
    type: 'requestReceived',
    title: 'New request',
    body: 'An NGO requested your donation',
    relatedDonationId: 'don1',
    relatedRequestId: 'req1',
    createdAt: serverTimestamp(),
    readAt: null,
    ...overrides,
  });
  it('participant-to-participant notification succeeds', async () => {
    await assertSucceeds(setDoc(ref('ngo1', 'notifications/n1'), note()));
  });
  it('participant can notify Admin about the request', async () => {
    await assertSucceeds(
      setDoc(
        ref('ngo1', 'notifications/n1'),
        note({ recipientUid: null, recipientRole: 'Admin' }),
      ),
    );
  });
  it('admin can notify a participant', async () => {
    await assertSucceeds(
      setDoc(
        ref('admin1', 'notifications/n1'),
        note({ actorUid: 'admin1' }),
      ),
    );
  });
  it('notifying an unrelated user is denied', async () => {
    await assertFails(
      setDoc(ref('ngo1', 'notifications/n1'), note({ recipientUid: 'donor2' })),
    );
  });
  it('notification with no related request/donation is denied', async () => {
    await assertFails(
      setDoc(
        ref('ngo1', 'notifications/n1'),
        note({ relatedDonationId: null, relatedRequestId: null }),
      ),
    );
  });
  it('unrelated NGO cannot notify the donor about the donation', async () => {
    await assertFails(
      setDoc(
        ref('ngo2', 'notifications/n1'),
        note({ actorUid: 'ngo2', relatedRequestId: null }),
      ),
    );
  });
  it('forged actorUid is denied', async () => {
    await assertFails(
      setDoc(ref('ngo2', 'notifications/n1'), note({ actorUid: 'ngo1' })),
    );
  });
  it('recipient reads and marks read; others cannot; body immutable', async () => {
    await seedDoc(
      'notifications/n1',
      note({ createdAt: hours(-1) }),
    );
    await assertSucceeds(getDoc(ref('donor1', 'notifications/n1')));
    await assertFails(getDoc(ref('donor2', 'notifications/n1')));
    await assertSucceeds(
      updateDoc(ref('donor1', 'notifications/n1'), {
        readAt: serverTimestamp(),
      }),
    );
    await assertFails(
      updateDoc(ref('donor1', 'notifications/n1'), { body: 'Edited' }),
    );
  });
});

describe('Admin is monitoring-only', () => {
  it('admin cannot approve or reject a pending request', async () => {
    await reset(async (d) => {
      await setDoc(doc(d, 'pickupRequests/req1'), requestDoc());
      await setDoc(doc(d, 'activePickupRequests/don1_ngo1'), lockDoc());
    });
    await assertFails(
      upd('admin1', 'pickupRequests/req1', { status: 'approved' }),
    );
    await assertFails(
      upd('admin1', 'pickupRequests/req1', {
        status: 'rejected',
        reason: 'No',
      }),
    );
  });
  it('admin cannot collect or deliver', async () => {
    await reset(async (d) => {
      await setDoc(doc(d, 'donations/don1'), approvedDonation());
      await setDoc(
        doc(d, 'pickupRequests/req1'),
        requestDoc({ status: 'scheduled', confirmedPickupTime: hours(6) }),
      );
      await setDoc(doc(d, 'allocations/req1'), allocationDoc());
      await setDoc(doc(d, 'activePickupRequests/don1_ngo1'), lockDoc());
    });
    await assertFails(
      upd('admin1', 'pickupRequests/req1', {
        status: 'collected',
        collectedQuantity: 40,
        collectedAt: nowTs(),
      }),
    );
    await seedDoc(
      'pickupRequests/req1',
      requestDoc({
        status: 'collected',
        collectedQuantity: 40,
        collectedAt: hours(-1),
      }),
    );
    await assertFails(
      upd('admin1', 'pickupRequests/req1', {
        status: 'delivered',
        deliveredAt: nowTs(),
        distributedQuantity: 40,
        beneficiaryCount: 10,
        remainingAfterDistribution: 0,
      }),
    );
  });
  it('admin cannot edit donation content or request message', async () => {
    await assertFails(upd('admin1', 'donations/don1', { foodName: 'Cake' }));
    await seedDoc('pickupRequests/req1', requestDoc());
    await assertFails(
      upd('admin1', 'pickupRequests/req1', { message: 'Edited' }),
    );
  });
});

describe('Admin moderation limits', () => {
  it('hide an open listing with a reason succeeds', async () => {
    await assertSucceeds(
      upd('admin1', 'donations/don1', {
        status: 'underReview',
        statusBeforeReview: 'available',
        moderationReason: 'Check photos',
      }),
    );
  });
  it('hide without a reason / hide a draft is denied', async () => {
    await assertFails(
      upd('admin1', 'donations/don1', {
        status: 'underReview',
        statusBeforeReview: 'available',
        moderationReason: '',
      }),
    );
    await seedDoc('donations/don1', donationDoc({ status: 'draft' }));
    await assertFails(
      upd('admin1', 'donations/don1', {
        status: 'underReview',
        statusBeforeReview: 'draft',
        moderationReason: 'Check',
      }),
    );
  });
  it('restore only to the recorded pre-review status', async () => {
    await seedDoc(
      'donations/don1',
      donationDoc({
        status: 'underReview',
        statusBeforeReview: 'available',
        moderationReason: 'Check',
      }),
    );
    await assertFails(
      upd('admin1', 'donations/don1', {
        status: 'partiallyReserved',
        statusBeforeReview: null,
        moderationReason: 'Restored',
      }),
    );
    await assertSucceeds(
      upd('admin1', 'donations/don1', {
        status: 'available',
        statusBeforeReview: null,
        moderationReason: 'Restored',
      }),
    );
  });
  it('remove available with nothing reserved succeeds', async () => {
    await assertSucceeds(
      upd('admin1', 'donations/don1', {
        status: 'cancelled',
        cancelledByAdmin: true,
        moderationReason: 'Unsafe listing',
      }),
    );
  });
  it('remove with reserved quantity / without reason / without flag denied', async () => {
    await seedDoc('donations/don1', approvedDonation());
    await assertFails(
      upd('admin1', 'donations/don1', {
        status: 'cancelled',
        cancelledByAdmin: true,
        moderationReason: 'Unsafe',
      }),
    );
    await seedDoc('donations/don1', donationDoc());
    await assertFails(
      upd('admin1', 'donations/don1', {
        status: 'cancelled',
        cancelledByAdmin: true,
        moderationReason: '',
        cancellationReason: '',
      }),
    );
    await assertFails(
      upd('admin1', 'donations/don1', {
        status: 'cancelled',
        moderationReason: 'Unsafe',
      }),
    );
  });
  it('expire only after the deadline', async () => {
    await assertFails(
      upd('admin1', 'donations/don1', {
        status: 'expired',
        expiredAt: nowTs(),
      }),
    );
    await seedDoc(
      'donations/don1',
      donationDoc({ safeUseDeadline: hours(-1), pickupEnd: hours(-2) }),
    );
    await assertSucceeds(
      upd('admin1', 'donations/don1', {
        status: 'expired',
        expiredAt: nowTs(),
      }),
    );
  });
  it('moderation requires claim + active Admin doc', async () => {
    for (const actor of ['adminNoClaim', 'adminClaimOnly', 'adminSuspended']) {
      await assertFails(
        upd(actor, 'donations/don1', {
          status: 'underReview',
          statusBeforeReview: 'available',
          moderationReason: 'Check',
        }),
      );
    }
  });
  it('admin moderation cannot move counters', async () => {
    await assertFails(
      upd('admin1', 'donations/don1', {
        status: 'underReview',
        statusBeforeReview: 'available',
        moderationReason: 'Check',
        allocatedQuantity: 40,
        remainingQuantity: 60,
      }),
    );
  });
});

describe('distribution records are create-only and must match', () => {
  const deliveredAt = hours(-1);
  const seedDelivered = (status = 'delivered') =>
    reset(async (d) => {
      await setDoc(
        doc(d, 'pickupRequests/req1'),
        requestDoc({
          status,
          collectedQuantity: 40,
          collectedAt: hours(-2),
          deliveredAt: status === 'delivered' ? deliveredAt : null,
          distributedQuantity: 40,
          beneficiaryCount: 10,
          remainingAfterDistribution: 0,
        }),
      );
    });
  const record = (overrides = {}) => ({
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
    ...overrides,
  });
  it('matching record for a delivered request succeeds', async () => {
    await seedDelivered();
    await assertSucceeds(
      setDoc(ref('ngo1', 'distributionRecords/req1'), record()),
    );
  });
  it('mismatched quantities are denied', async () => {
    await seedDelivered();
    await assertFails(
      setDoc(
        ref('ngo1', 'distributionRecords/req1'),
        record({ quantityDistributed: 39 }),
      ),
    );
    await assertFails(
      setDoc(
        ref('ngo1', 'distributionRecords/req1'),
        record({ beneficiaryCount: 11 }),
      ),
    );
  });
  it('record before delivery / by the donor is denied', async () => {
    await seedDelivered('collected');
    await assertFails(
      setDoc(ref('ngo1', 'distributionRecords/req1'), record()),
    );
    await seedDelivered();
    await assertFails(
      setDoc(ref('donor1', 'distributionRecords/req1'), record()),
    );
  });
  it('record update and delete are denied', async () => {
    await seedDelivered();
    await seedDoc('distributionRecords/req1', {
      ...record(),
      createdAt: hours(-1),
      updatedAt: hours(-1),
    });
    await assertFails(
      upd('ngo1', 'distributionRecords/req1', { note: 'Edited' }),
    );
    await assertFails(deleteDoc(ref('ngo1', 'distributionRecords/req1')));
    await assertFails(deleteDoc(ref('admin1', 'distributionRecords/req1')));
  });
});

describe('server-only collections', () => {
  beforeEach(async () =>
    reset(async (d) => {
      await setDoc(doc(d, 'auditLogs/a1'), { action: 'x', actorUid: 'admin1' });
      await setDoc(doc(d, 'ngoVerifications/v1'), {
        ngoUid: 'ngo1',
        status: 'pending',
      });
    }),
  );
  it('auditLogs: admin read only, no client writes', async () => {
    await assertSucceeds(getDoc(ref('admin1', 'auditLogs/a1')));
    await assertFails(getDoc(ref('donor1', 'auditLogs/a1')));
    await assertFails(setDoc(ref('admin1', 'auditLogs/a2'), { action: 'y' }));
    await assertFails(upd('admin1', 'auditLogs/a1', { action: 'y' }));
    await assertFails(deleteDoc(ref('admin1', 'auditLogs/a1')));
  });
  it('ngoVerifications: own/admin read, no client writes', async () => {
    await assertSucceeds(getDoc(ref('ngo1', 'ngoVerifications/v1')));
    await assertSucceeds(getDoc(ref('admin1', 'ngoVerifications/v1')));
    await assertFails(getDoc(ref('ngo2', 'ngoVerifications/v1')));
    await assertFails(
      setDoc(ref('ngo1', 'ngoVerifications/v2'), {
        ngoUid: 'ngo1',
        status: 'verified',
      }),
    );
    await assertFails(
      upd('admin1', 'ngoVerifications/v1', { status: 'verified' }),
    );
  });
});

describe('delete is denied everywhere', () => {
  beforeEach(async () =>
    reset(async (d) => {
      await setDoc(doc(d, 'pickupRequests/req1'), requestDoc());
      await setDoc(doc(d, 'activePickupRequests/don1_ngo1'), lockDoc());
      await setDoc(doc(d, 'allocations/req1'), allocationDoc());
      await setDoc(doc(d, 'donationPrivate/don1'), donationPrivateDoc());
      await setDoc(
        doc(d, 'donationPrivate/don1/approvedNgos/ngo1'),
        markerDoc(),
      );
      await setDoc(doc(d, 'pickupRequestPrivate/req1'), codePrivateDoc());
      await setDoc(doc(d, 'pickupCodeAttempts/req1'), attemptDoc());
      await setDoc(doc(d, 'notifications/n1'), {
        recipientUid: 'donor1',
        recipientRole: null,
        actorUid: 'ngo1',
        type: 'x',
        title: 't',
        body: 'b',
        relatedDonationId: 'don1',
        relatedRequestId: 'req1',
        createdAt: hours(-1),
        readAt: null,
      });
    }),
  );
  const cases = [
    ['donor1', 'users/donor1'],
    ['ngo1', 'ngoProfiles/ngo1'],
    ['donor1', 'donations/don1'],
    ['admin1', 'donations/don1'],
    ['ngo1', 'pickupRequests/req1'],
    ['donor1', 'activePickupRequests/don1_ngo1'],
    ['donor1', 'allocations/req1'],
    ['donor1', 'donationPrivate/don1'],
    ['donor1', 'donationPrivate/don1/approvedNgos/ngo1'],
    ['donor1', 'pickupRequestPrivate/req1'],
    ['ngo1', 'pickupCodeAttempts/req1'],
    ['donor1', 'notifications/n1'],
  ];
  for (const [actor, path] of cases) {
    it(`${actor} cannot delete ${path}`, async () => {
      await assertFails(deleteDoc(ref(actor, path)));
    });
  }
});

describe('deviceTokens: own-token only (Phase 9)', () => {
  const tokenDoc = (uid, over = {}) => ({
    uid,
    token: 'fcm-token-1',
    platform: 'android',
    createdAt: serverTimestamp(),
    updatedAt: serverTimestamp(),
    ...over,
  });
  beforeEach(async () =>
    reset(async (d) => {
      await setDoc(doc(d, 'deviceTokens/tok1'), {
        uid: 'donor1',
        token: 'fcm-token-1',
        platform: 'android',
        createdAt: hours(-1),
        updatedAt: hours(-1),
      });
      await setDoc(doc(d, 'pushDeliveries/n1'), { status: 'sent' });
    }),
  );
  it('owner can create, read, update and delete their own token', async () => {
    await assertSucceeds(
      setDoc(ref('donor1', 'deviceTokens/tok2'), tokenDoc('donor1')),
    );
    await assertSucceeds(getDoc(ref('donor1', 'deviceTokens/tok1')));
    await assertSucceeds(
      getDocs(query(
        collection(db('donor1'), 'deviceTokens'),
        where('uid', '==', 'donor1'),
      )),
    );
    await assertSucceeds(
      upd('donor1', 'deviceTokens/tok1', { token: 'fcm-token-2' }),
    );
    await assertSucceeds(deleteDoc(ref('donor1', 'deviceTokens/tok1')));
  });
  it("another user's token is unreachable, Admin included", async () => {
    await assertFails(getDoc(ref('ngo1', 'deviceTokens/tok1')));
    await assertFails(getDoc(ref('admin1', 'deviceTokens/tok1')));
    await assertFails(
      getDocs(query(
        collection(db('ngo1'), 'deviceTokens'),
        where('uid', '==', 'donor1'),
      )),
    );
    await assertFails(
      upd('ngo1', 'deviceTokens/tok1', { token: 'forged' }),
    );
    await assertFails(deleteDoc(ref('ngo1', 'deviceTokens/tok1')));
    // No existence oracle for a missing token either.
    await assertFails(getDoc(ref('donor1', 'deviceTokens/nope')));
  });
  it('cannot register a token for someone else or with extra fields', async () => {
    await assertFails(
      setDoc(ref('ngo1', 'deviceTokens/tok3'), tokenDoc('donor1')),
    );
    await assertFails(
      setDoc(
        ref('donor1', 'deviceTokens/tok4'),
        tokenDoc('donor1', { role: 'Admin' }),
      ),
    );
    await assertFails(
      setDoc(
        ref('donor1', 'deviceTokens/tok5'),
        tokenDoc('donor1', { platform: 'carrier-pigeon' }),
      ),
    );
    await assertFails(
      setDoc(ref('donor1', 'deviceTokens/tok6'), tokenDoc('donor1', {
        token: '',
      })),
    );
  });
  it('uid is immutable on update', async () => {
    await assertFails(
      upd('donor1', 'deviceTokens/tok1', { uid: 'ngo1' }),
    );
  });
  it('pushDeliveries is server-only', async () => {
    await assertFails(getDoc(ref('admin1', 'pushDeliveries/n1')));
    await assertFails(
      setDoc(ref('admin1', 'pushDeliveries/n2'), { status: 'sent' }),
    );
    await assertFails(
      upd('admin1', 'pushDeliveries/n1', { status: 'failed' }),
    );
    await assertFails(deleteDoc(ref('admin1', 'pushDeliveries/n1')));
  });
});
