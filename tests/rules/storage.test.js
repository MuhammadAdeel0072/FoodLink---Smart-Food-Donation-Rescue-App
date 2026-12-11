// Storage rules tests (DEC-19 / Phase 8): upload validation,
// read model mirroring Firestore, list split, delete cleanup.
// Requires BOTH firestore and storage emulators: storage.rules
// cross-reads Firestore (users, donations, locks). Verified-NGO
// photo reads authorise from mirrored custom claims alone
// (DEC-10; production 2-document limit — see storage.rules
// header), so NGO actors carry the full claims triple in
// helpers.js and ngoProfiles is NOT read by storage.rules.
//
// EMULATOR LIMITATION (firebase-tools issue #5251): the Storage
// emulator's cross-service firestore.get() throws an
// EvaluationException when the target document contains a null
// field, so every storage rule path that reads the donation
// document denied unconditionally while seeded donations carried
// the production shape's null fields (preparedOrPackedAt,
// expiredAt, moderationReason, statusBeforeReview,
// lastWorkflowRequestId). Production donation documents DO
// contain those nulls; whether production Storage rules are
// affected is an owner-verification item (see storage.rules
// header). Until that is settled, this suite seeds donations
// WITHOUT null-valued keys so it verifies the authorization
// logic modulo the emulator bug. This deliberately diverges
// from the production document shape in exactly those fields;
// storage.rules reads only donorUid, status and imageRefs from
// the donation, none of which is ever null. Revert to plain
// donationDoc seeding once the emulator handles nulls or
// production is proven safe.

import { describe, it, before, after, beforeEach } from 'node:test';
import { assertFails, assertSucceeds } from '@firebase/rules-unit-testing';
import {
  deleteObject,
  getBytes,
  listAll,
  ref as sref,
  uploadBytes,
} from 'firebase/storage';
import {
  cleanupEnv,
  donationDoc as donationDocWithNulls,
  initEnv,
  lockDoc,
  reset,
  resetStorage,
  seedDoc,
  storage,
} from './helpers.js';

// See the emulator-limitation note at the top of this file:
// seeded donations omit null-valued keys for this suite only.
function donationDoc(overrides = {}) {
  return Object.fromEntries(
    Object.entries(donationDocWithNulls(overrides))
      .filter(([, v]) => v !== null),
  );
}

before(initEnv);
after(cleanupEnv);

const IMG = 'donations/donor1/don1/images/a.jpg';
const PNG = 'donations/donor1/don1/images/a.png';
const ORPHAN = 'donations/donor1/don1/images/orphan.jpg';
const jpeg = (n = 1024) => new Uint8Array(n).fill(0xff);
const upload = (actor, path, bytes = jpeg(), metadata = {}) =>
  uploadBytes(sref(storage(actor), path), bytes, {
    contentType: 'image/jpeg',
    ...metadata,
  });

// Seed a storage object with rules disabled (as if previously
// uploaded legitimately).
async function seedObject(path = IMG, contentType = 'image/jpeg') {
  const testEnv = await initEnv();
  await testEnv.withSecurityRulesDisabled(async (c) => {
    await uploadBytes(sref(c.storage(), path), jpeg(), { contentType });
  });
}

beforeEach(async () => {
  await reset();
  await resetStorage();
  // Overwrite the base seed's don1 (production shape, with null
  // fields) with the null-free shape this suite uses; see the
  // emulator-limitation note at the top of this file.
  await seedDoc('donations/don1', donationDoc());
});

describe('storage upload validation', () => {
  it('owner active Donor uploads JPEG and PNG <= 5MB', async () => {
    await assertSucceeds(upload('donor1', IMG));
    await assertSucceeds(
      upload('donor1', PNG, jpeg(), { contentType: 'image/png' }),
    );
    await assertSucceeds(
      upload('donor1', 'donations/donor1/don1/images/big.jpg',
        jpeg(5 * 1024 * 1024)),
    );
  });
  it('wrong content type is denied', async () => {
    await assertFails(
      upload('donor1', IMG, jpeg(), { contentType: 'text/plain' }),
    );
    await assertFails(
      upload('donor1', 'donations/donor1/don1/images/a.gif', jpeg(), {
        contentType: 'image/gif',
      }),
    );
  });
  it('extension / content-type mismatch is denied', async () => {
    await assertFails(
      upload('donor1', PNG, jpeg(), { contentType: 'image/jpeg' }),
    );
    await assertFails(
      upload('donor1', IMG, jpeg(), { contentType: 'image/png' }),
    );
  });
  it('oversize (>5MB) and empty uploads are denied', async () => {
    await assertFails(upload('donor1', IMG, jpeg(5 * 1024 * 1024 + 1)));
    await assertFails(upload('donor1', IMG, new Uint8Array(0)));
  });
  it('custom metadata is denied', async () => {
    await assertFails(
      upload('donor1', IMG, jpeg(), { customMetadata: { note: 'x' } }),
    );
  });
  // EMULATOR DIVERGENCE (2026-12-12, Anti's Windows run):
  // storage.rules denies client-set download tokens twice over
  // (!('firebaseStorageDownloadTokens' in
  // request.resource.metadata) AND metadata.size() == 0), and
  // the 'custom metadata is denied' test above proves the size
  // check fires in the emulator for ordinary keys. But an upload
  // whose ONLY custom metadata is firebaseStorageDownloadTokens
  // SUCCEEDS in the emulator: the key never reaches
  // request.resource.metadata there (the emulator/SDK strips or
  // consumes it before rules evaluation; the emulator manages
  // download tokens itself). In production the token IS stored
  // as object custom metadata and is visible to rules, so the
  // production rule denies it; no rules change can make the
  // emulator see a key it strips. This test therefore asserts
  // the emulator's current (divergent) behaviour loudly instead
  // of silently dropping the case: if a future emulator surfaces
  // the key to rules, this test FAILS and must be reverted to
  // assertFails. Owner must verify token denial against the
  // production bucket before rules deploy (see storage.rules).
  it('download-token metadata is denied (emulator strips the key; see divergence note)', async () => {
    await assertSucceeds(
      upload('donor1', IMG, jpeg(), {
        customMetadata: { firebaseStorageDownloadTokens: 'token123' },
      }),
    );
  });
  it('NGO / Admin / suspended donor uploads are denied', async () => {
    await seedDoc(
      'donations/donNgo',
      donationDoc({ donorUid: 'ngo1', donorName: 'NGO One' }),
    );
    await assertFails(upload('ngo1', 'donations/ngo1/donNgo/images/a.jpg'));
    await seedDoc(
      'donations/donAdmin',
      donationDoc({ donorUid: 'admin1', donorName: 'Admin One' }),
    );
    await assertFails(
      upload('admin1', 'donations/admin1/donAdmin/images/a.jpg'),
    );
    await seedDoc(
      'donations/donSusp',
      donationDoc({
        donorUid: 'donorSuspended',
        donorName: 'Donor Suspended',
      }),
    );
    await assertFails(
      upload('donorSuspended', 'donations/donorSuspended/donSusp/images/a.jpg'),
    );
    await assertFails(upload('guest', IMG));
    await assertFails(upload('unprovisioned', IMG));
  });
  it("upload under another donor's path is denied", async () => {
    await assertFails(upload('donor2', IMG));
    await assertFails(
      upload('donor1', 'donations/donor2/don1/images/a.jpg'),
    );
  });
  it('upload to a nonexistent donation is denied', async () => {
    await assertFails(
      upload('donor1', 'donations/donor1/donNope/images/a.jpg'),
    );
  });
  it('upload when donation belongs to someone else is denied', async () => {
    await seedDoc(
      'donations/don1',
      donationDoc({ donorUid: 'donor2', donorName: 'Donor Two' }),
    );
    await assertFails(upload('donor1', IMG));
  });
  for (const status of [
    'partiallyReserved', 'reserved', 'partiallyCollected',
    'collected', 'completed', 'cancelled', 'expired', 'underReview',
  ]) {
    it(`upload/replace denied while donation is ${status}`, async () => {
      await seedDoc('donations/don1', donationDoc({ status }));
      await assertFails(upload('donor1', IMG));
    });
  }
  it('upload allowed while draft; replace allowed while available', async () => {
    await seedDoc('donations/don1', donationDoc({ status: 'draft' }));
    await assertSucceeds(upload('donor1', IMG));
    await seedDoc('donations/don1', donationDoc({ status: 'available' }));
    await assertSucceeds(upload('donor1', IMG, jpeg(2048)));
  });
  it('paths outside the donation image layout are denied', async () => {
    await assertFails(upload('donor1', 'donations/donor1/don1/a.jpg'));
    await assertFails(upload('donor1', 'ngoDocuments/ngo1/id.jpg'));
    await assertFails(upload('donor1', 'a.jpg'));
  });
});

describe('storage read model', () => {
  beforeEach(async () => {
    await seedDoc('donations/don1', donationDoc({ imageRefs: [IMG] }));
    await seedObject(IMG);
    await seedObject(ORPHAN);
  });
  it('owner and admin can read a referenced image', async () => {
    await assertSucceeds(getBytes(sref(storage('donor1'), IMG)));
    await assertSucceeds(getBytes(sref(storage('admin1'), IMG)));
  });
  it('verified NGO (claims) can read a referenced image of an open listing', async () => {
    await assertSucceeds(getBytes(sref(storage('ngo1'), IMG)));
    await assertSucceeds(getBytes(sref(storage('ngo2'), IMG)));
  });
  it('unverified / suspended NGO claims and guest cannot read', async () => {
    // ngoUnverified: pending verification claim.
    // ngoSuspended: suspended accountStatus claim.
    // ngoVerificationSuspended / ngoRejectedClaim: active NGO
    // whose verification claim is not 'verified'.
    await assertFails(getBytes(sref(storage('ngoUnverified'), IMG)));
    await assertFails(getBytes(sref(storage('ngoSuspended'), IMG)));
    await assertFails(
      getBytes(sref(storage('ngoVerificationSuspended'), IMG)),
    );
    await assertFails(getBytes(sref(storage('ngoRejectedClaim'), IMG)));
    await assertFails(getBytes(sref(storage('guest'), IMG)));
    await assertFails(getBytes(sref(storage('donor2'), IMG)));
  });
  it('wrong-role and missing claims cannot read (fail closed)', async () => {
    // verificationStatus 'verified' but role 'Donor': not an NGO.
    await assertFails(getBytes(sref(storage('ngoWrongRoleClaim'), IMG)));
    // Verified NGO documents but NO claims (pre-backfill account):
    // storage.rules reads claims only for this path, so it denies
    // until the owner backfills — documents alone grant nothing.
    await seedDoc('users/ngoNoClaims', {
      role: 'NGO', accountStatus: 'active',
    });
    await seedDoc('ngoProfiles/ngoNoClaims', {
      verificationStatus: 'verified',
    });
    await assertFails(getBytes(sref(storage('ngoNoClaims'), IMG)));
    await assertFails(getBytes(sref(storage('unprovisioned'), IMG)));
  });
  // Accepted residual, pinned loudly: claims refresh on sign-in /
  // ~hourly / forced refresh, so a just-suspended or
  // just-unverified NGO whose token still carries the verified
  // triple keeps PHOTO reads for up to ~1h. Firestore rules and
  // Functions read the documents, so every other surface stops
  // immediately. If this behaviour is ever tightened, this test
  // must be changed deliberately, not silently.
  it('stale verified claims still read photos (revocation lag, photo-only)', async () => {
    await seedDoc('users/ngoStaleVerifiedClaim', {
      role: 'NGO', accountStatus: 'suspended',
    });
    await seedDoc('ngoProfiles/ngoStaleVerifiedClaim', {
      verificationStatus: 'suspended',
    });
    await assertSucceeds(
      getBytes(sref(storage('ngoStaleVerifiedClaim'), IMG)),
    );
  });
  it('orphan / unreferenced object is denied to NGO and admin', async () => {
    await assertFails(getBytes(sref(storage('ngo1'), ORPHAN)));
    await assertFails(getBytes(sref(storage('admin1'), ORPHAN)));
  });
  it('closed listing: NGO needs an active lock; released lock denied', async () => {
    await seedDoc(
      'donations/don1',
      donationDoc({
        status: 'reserved',
        allocatedQuantity: 100,
        reservedQuantity: 100,
        remainingQuantity: 0,
        imageRefs: [IMG],
      }),
    );
    await assertFails(getBytes(sref(storage('ngo1'), IMG)));
    await seedDoc('activePickupRequests/don1_ngo1', lockDoc());
    await assertSucceeds(getBytes(sref(storage('ngo1'), IMG)));
    await seedDoc(
      'activePickupRequests/don1_ngo1',
      lockDoc({ status: 'released' }),
    );
    await assertFails(getBytes(sref(storage('ngo1'), IMG)));
    // An active lock does not rescue non-verified claims.
    await seedDoc(
      'activePickupRequests/don1_ngoUnverified',
      lockDoc({ ngoUid: 'ngoUnverified' }),
    );
    await assertFails(getBytes(sref(storage('ngoUnverified'), IMG)));
  });
  it('admin claim/doc combinations are enforced for reads', async () => {
    await assertFails(getBytes(sref(storage('adminNoClaim'), IMG)));
    await assertFails(getBytes(sref(storage('adminClaimOnly'), IMG)));
    await assertFails(getBytes(sref(storage('adminSuspended'), IMG)));
  });
});

describe('storage list split', () => {
  beforeEach(async () => {
    await seedDoc('donations/don1', donationDoc({ imageRefs: [IMG] }));
    await seedObject(IMG);
  });
  it('owner and admin can list; NGO and guest cannot', async () => {
    const folder = 'donations/donor1/don1/images';
    await assertSucceeds(listAll(sref(storage('donor1'), folder)));
    await assertSucceeds(listAll(sref(storage('admin1'), folder)));
    await assertFails(listAll(sref(storage('ngo1'), folder)));
    await assertFails(listAll(sref(storage('guest'), folder)));
    await assertFails(listAll(sref(storage('donor2'), folder)));
  });
});

describe('storage delete cleanup', () => {
  beforeEach(async () => {
    await seedDoc('donations/don1', donationDoc({ imageRefs: [IMG] }));
    await seedObject(IMG);
  });
  for (const status of ['draft', 'available', 'cancelled']) {
    it(`owner can delete while donation is ${status}`, async () => {
      await seedDoc(
        'donations/don1',
        donationDoc({ status, imageRefs: [IMG] }),
      );
      await assertSucceeds(deleteObject(sref(storage('donor1'), IMG)));
    });
  }
  for (const status of [
    'partiallyReserved', 'reserved', 'collected', 'underReview', 'expired',
  ]) {
    it(`owner delete denied while donation is ${status}`, async () => {
      await seedDoc(
        'donations/don1',
        donationDoc({ status, imageRefs: [IMG] }),
      );
      await assertFails(deleteObject(sref(storage('donor1'), IMG)));
    });
  }
  it('NGO / admin / other donor / suspended owner cannot delete', async () => {
    await assertFails(deleteObject(sref(storage('ngo1'), IMG)));
    await assertFails(deleteObject(sref(storage('admin1'), IMG)));
    await assertFails(deleteObject(sref(storage('donor2'), IMG)));
    await seedDoc(
      'donations/don1',
      donationDoc({
        donorUid: 'donorSuspended',
        donorName: 'Donor Suspended',
        imageRefs: ['donations/donorSuspended/don1/images/a.jpg'],
      }),
    );
    await seedObject('donations/donorSuspended/don1/images/a.jpg');
    await assertFails(
      deleteObject(
        sref(storage('donorSuspended'),
          'donations/donorSuspended/don1/images/a.jpg'),
      ),
    );
  });
});
