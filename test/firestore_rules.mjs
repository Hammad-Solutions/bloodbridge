import assert from 'node:assert/strict';
import { readFile } from 'node:fs/promises';
import { createRequire } from 'node:module';
import path from 'node:path';

const tools = createRequire(path.resolve('.bloodline-local/firebase-tools/package.json'));
const { initializeTestEnvironment, assertFails, assertSucceeds } = tools('@firebase/rules-unit-testing');
const { collection, doc, getDoc, getDocs, setDoc, updateDoc, deleteDoc,
  writeBatch, serverTimestamp, GeoPoint, query, where, orderBy, limit } = tools('firebase/firestore');
const env = await initializeTestEnvironment({
  projectId: 'demo-bloodbridge',
  firestore: { host: '127.0.0.1', port: 8080, rules: await readFile('firestore.rules', 'utf8') },
});
const privateRef = (db, uid) => doc(db, 'privateProfiles', uid);
const publicRef = (db, uid) => doc(db, 'publicDirectory', uid);
const donor = {
  kind: 'individual', name: 'Donor Fixture', city: 'Karachi',
  address: 'Private fixture address', bloodGroup: 'O+', role: 'donor',
  point: new GeoPoint(24.9111, 67.0937), listed: true,
  organizationName: '', phone: '03001234567', consentAt: serverTimestamp(),
  updatedAt: serverTimestamp(), savedIds: [],
  showName: true, showBloodGroup: true, showPhone: false, showPhoto: false,
  photo: 'test-photo', donationCount: 3,
};
const listing = {
  kind: 'donor', name: donor.name, city: donor.city, bloodGroup: 'O+',
  address: '', phone: '', latitude: 2491, longitude: 6709, donationCount: 3,
};
try {
  await env.clearFirestore();
  const guest = env.unauthenticatedContext().firestore();
  const member = env.authenticatedContext('donor', { email_verified: false }).firestore();
  const other = env.authenticatedContext('other').firestore();
  const hospital = env.authenticatedContext('hospital', { email_verified: false }).firestore();

  await assertFails(setDoc(privateRef(guest, 'donor'), donor));
  await assertFails(setDoc(privateRef(member, 'donor'), donor));
  await assertFails(setDoc(publicRef(member, 'donor'), listing));
  const publish = writeBatch(member);
  publish.set(privateRef(member, 'donor'), donor);
  publish.set(publicRef(member, 'donor'), listing);
  await assertSucceeds(publish.commit());
  await assertSucceeds(getDoc(privateRef(member, 'donor')));
  await assertFails(getDoc(privateRef(guest, 'donor')));
  await assertFails(getDoc(privateRef(other, 'donor')));
  await assertFails(getDocs(collection(member, 'privateProfiles')));
  await assertFails(getDocs(collection(guest, 'publicDirectory')));
  assert.deepEqual((await assertSucceeds(getDoc(publicRef(guest, 'donor')))).data(), listing);
  assert.equal((await assertSucceeds(getDocs(query(collection(guest, 'publicDirectory'), limit(100))))).size, 1);

  await assertFails(setDoc(publicRef(other, 'donor'), listing));
  await assertFails(setDoc(publicRef(member, 'donor'), { ...listing, address: donor.address }));
  await assertFails(setDoc(publicRef(member, 'donor'), { ...listing, email: 'private@example.test' }));
  await assertFails(setDoc(publicRef(member, 'donor'), { ...listing, latitude: 24.9111 }));
  await assertFails(setDoc(publicRef(member, 'donor'), { ...listing, phone: donor.phone }));
  await assertFails(setDoc(publicRef(member, 'donor'), { ...listing, photo: donor.photo }));
  await assertFails(updateDoc(privateRef(member, 'donor'), { phone: '', updatedAt: serverTimestamp() }));
  await assertFails(updateDoc(privateRef(member, 'donor'), { bloodGroup: 'unknown', updatedAt: serverTimestamp() }));
  await assertFails(updateDoc(privateRef(member, 'donor'), { point: null, updatedAt: serverTimestamp() }));

  const hide = writeBatch(member);
  hide.update(privateRef(member, 'donor'), {
    showName: false, showBloodGroup: false, showPhone: true, updatedAt: serverTimestamp(),
  });
  hide.set(publicRef(member, 'donor'), {
    ...listing, name: 'BloodBridge donor', bloodGroup: 'unknown', phone: donor.phone,
  });
  await assertSucceeds(hide.commit());
  const publicDetails = (await getDoc(publicRef(guest, 'donor'))).data();
  assert.equal(publicDetails.name, 'BloodBridge donor');
  assert.equal(publicDetails.bloodGroup, 'unknown');
  assert.equal(publicDetails.phone, donor.phone);
  assert.equal(publicDetails.photo, undefined);

  const requestRef = (db, id) => doc(db, 'bloodRequests', id);
  const request = {
    author: 'hospital', donor: '', status: 'open', urgency: 'emergency',
    component: 'platelets', bloodGroup: 'O+', units: 2, contact: '',
    hospital: 'Fixture hospital', city: 'Karachi',
    neededBy: new Date(Date.now() + 86400000), createdAt: serverTimestamp(),
  };
  await env.withSecurityRulesDisabled(async (context) => {
    await setDoc(privateRef(context.firestore(), 'hospital'), {
      kind: 'hospital', name: 'Private contact', organizationName: 'Fixture hospital',
    });
  });
  await assertFails(setDoc(requestRef(guest, 'board'), request));
  await assertFails(setDoc(requestRef(hospital, 'bad'), { ...request, urgency: 'invalid' }));
  await assertFails(setDoc(requestRef(hospital, 'self'), { ...request, donor: 'hospital' }));
  await assertFails(setDoc(requestRef(hospital, 'fake-name'), {
    ...request, requesterName: 'Private contact',
  }));
  await assertFails(setDoc(requestRef(hospital, 'bad-point'), {
    ...request, hospitalPoint: { latitude: 24, longitude: 67 },
  }));
  await assertSucceeds(setDoc(requestRef(hospital, 'board'), request));
  await assertSucceeds(setDoc(requestRef(hospital, 'direct'), {
    ...request, donor: 'donor', urgency: 'normal', requesterName: 'Fixture hospital',
    hospitalPoint: new GeoPoint(24.9, 67.1),
  }));
  await assertFails(getDoc(requestRef(guest, 'board')));
  await assertFails(getDoc(requestRef(other, 'direct')));
  const direct = (await assertSucceeds(getDoc(requestRef(member, 'direct')))).data();
  assert.equal(direct.requesterName, 'Fixture hospital');
  assert.ok(direct.hospitalPoint.isEqual(new GeoPoint(24.9, 67.1)));
  const board = await assertSucceeds(getDocs(query(collection(other, 'bloodRequests'),
    where('donor', '==', ''), where('status', '==', 'open'), limit(100))));
  assert.deepEqual(board.docs.map((entry) => entry.id), ['board']);
  await env.withSecurityRulesDisabled(async (context) => {
    await setDoc(requestRef(context.firestore(), 'expired'), {
      ...request, neededBy: new Date(Date.now() - 86400000),
    });
  });
  const upcoming = () => query(collection(other, 'bloodRequests'),
    where('donor', '==', ''), where('status', '==', 'open'),
    where('neededBy', '>', new Date()), orderBy('neededBy'), limit(100));
  assert.deepEqual((await assertSucceeds(getDocs(upcoming()))).docs.map((entry) => entry.id), ['board']);
  const newDeadline = new Date(Date.now() + 3 * 86400000);
  await assertFails(updateDoc(requestRef(other, 'expired'), { neededBy: newDeadline }));
  await assertFails(updateDoc(requestRef(hospital, 'expired'), { neededBy: new Date(Date.now() + 33 * 86400000) }));
  await assertFails(updateDoc(requestRef(hospital, 'expired'), { neededBy: newDeadline, units: 99 }));
  await assertSucceeds(updateDoc(requestRef(hospital, 'expired'), { neededBy: newDeadline }));
  assert.deepEqual((await assertSucceeds(getDocs(upcoming()))).docs.map((entry) => entry.id), ['board','expired']);
  await assertSucceeds(updateDoc(requestRef(hospital, 'expired'), { status: 'closed' }));
  await assertFails(updateDoc(requestRef(hospital, 'expired'), { neededBy: new Date(Date.now() + 4 * 86400000) }));
  await assertSucceeds(deleteDoc(requestRef(hospital, 'expired')));
  const normalAlerts = await assertSucceeds(getDocs(query(collection(member, 'bloodRequests'),
    where('donor', '==', ''), where('status', '==', 'open'), where('bloodGroup', '==', 'O+'),
    where('urgency', 'in', ['normal']), where('neededBy', '>', new Date()),
    orderBy('neededBy'), limit(100))));
  assert.equal(normalAlerts.size, 0);
  const received = await assertSucceeds(getDocs(query(collection(member, 'bloodRequests'),
    where('donor', '==', 'donor'), limit(100))));
  assert.deepEqual(received.docs.map((entry) => entry.id), ['direct']);
  const sent = await assertSucceeds(getDocs(query(collection(hospital, 'bloodRequests'),
    where('author', '==', 'hospital'), limit(100))));
  assert.equal(sent.size, 2);
  await assertFails(updateDoc(requestRef(other, 'direct'), { status: 'accepted' }));
  await assertFails(updateDoc(requestRef(member, 'direct'), { status: 'accepted', units: 50 }));
  await assertSucceeds(updateDoc(requestRef(member, 'direct'), { status: 'accepted' }));
  await assertSucceeds(updateDoc(requestRef(hospital, 'direct'), { status: 'closed' }));
  await assertFails(updateDoc(requestRef(member, 'direct'), { status: 'accepted' }));
  await assertSucceeds(updateDoc(requestRef(hospital, 'board'), { status: 'closed' }));
  await assertFails(getDoc(requestRef(other, 'board')));
  await assertSucceeds(deleteDoc(requestRef(hospital, 'board')));
  await assertSucceeds(deleteDoc(requestRef(hospital, 'direct')));

  const offerRef = (db, id) => doc(db, 'donationOffers', id);
  const offerId = 'offer-board_donor';
  const offer = {
    requestId: 'offer-board', author: 'hospital', donor: 'donor', donorName: '',
    requesterName: 'Fixture hospital', hospital: request.hospital, bloodGroup: 'O+',
    component: 'platelets', status: 'offered', createdAt: serverTimestamp(),
  };
  await assertSucceeds(setDoc(requestRef(hospital, 'offer-board'), {
    ...request, requesterName: 'Fixture hospital',
  }));
  await assertFails(setDoc(offerRef(member, offerId), { ...offer, donorName: donor.name }));
  await assertFails(setDoc(offerRef(member, offerId), { ...offer, status: 'accepted' }));
  await assertSucceeds(setDoc(offerRef(member, offerId), offer));
  await assertFails(setDoc(offerRef(member, offerId), offer));
  await assertFails(getDoc(offerRef(other, offerId)));
  await assertFails(updateDoc(offerRef(member, offerId), { status: 'accepted' }));
  const message = (db, id) => doc(db, 'donationOffers', offerId, 'messages', id);
  const firstMessage = { sender: 'donor', text: 'I can come today.', sentAt: serverTimestamp() };
  const sendMessage = (db, id, sender = 'donor') => {
    const batch = writeBatch(db);
    batch.set(message(db, id), { ...firstMessage, sender });
    batch.update(offerRef(db, offerId), { lastMessageId: id, lastMessageSender: sender });
    return batch.commit();
  };
  await assertFails(sendMessage(member, 'pending'));
  await assertSucceeds(updateDoc(offerRef(hospital, offerId), { status: 'accepted' }));
  await assertFails(setDoc(message(member, 'without-metadata'), firstMessage));
  await assertSucceeds(sendMessage(member, 'first'));
  await assertSucceeds(updateDoc(offerRef(hospital, offerId), { authorReadMessage: 'first' }));
  await assertFails(updateDoc(offerRef(member, offerId), { authorReadMessage: 'first' }));
  await assertSucceeds(getDoc(message(hospital, 'first')));
  await assertFails(getDoc(message(other, 'first')));
  const block = doc(hospital, 'memberBlocks', 'hospital', 'members', 'donor');
  await assertSucceeds(setDoc(block, { createdAt: serverTimestamp() }));
  await assertFails(sendMessage(member, 'blocked'));
  await assertFails(sendMessage(hospital, 'blocked', 'hospital'));
  await assertSucceeds(deleteDoc(block));
  await assertSucceeds(sendMessage(member, 'unblocked'));
  await assertSucceeds(setDoc(doc(member, 'safetyReports', 'test'), {
    reporter: 'donor', requestId: 'offer-board', offerId, reason: 'Spam', createdAt: serverTimestamp(),
  }));
  await assertFails(getDoc(doc(other, 'safetyReports', 'test')));
  await assertFails(updateDoc(offerRef(hospital, offerId), {
    status: 'confirmed', units: 2, confirmedAt: serverTimestamp(),
  }));
  const confirm = writeBatch(hospital);
  confirm.update(offerRef(hospital, offerId), {
    status: 'confirmed', units: 2, confirmedAt: serverTimestamp(),
  });
  confirm.update(requestRef(hospital, 'offer-board'), {
    status: 'fulfilled', confirmedUnits: 2, lastConfirmation: offerId,
  });
  await assertSucceeds(confirm.commit());
  assert.equal((await getDoc(requestRef(hospital, 'offer-board'))).data().confirmedUnits, 2);
  const history = await assertSucceeds(getDocs(query(collection(member, 'donationOffers'),
    where('donor', '==', 'donor'), where('status', '==', 'confirmed'), limit(100))));
  assert.equal(history.size, 1);
  await assertFails(sendMessage(member, 'after-fulfillment'));
  await assertSucceeds(getDoc(requestRef(member, 'offer-board')));
  await assertFails(getDoc(requestRef(other, 'offer-board')));
  await assertSucceeds(setDoc(requestRef(hospital, 'direct-offer'), { ...request, donor: 'donor' }));
  const acceptDirect = writeBatch(member);
  acceptDirect.update(requestRef(member, 'direct-offer'), { status: 'accepted' });
  acceptDirect.set(offerRef(member, 'direct-offer_donor'), {
    ...offer, requestId: 'direct-offer', requesterName: '', status: 'accepted',
  });
  await assertSucceeds(acceptDirect.commit());
  await assertSucceeds(getDoc(offerRef(hospital, 'direct-offer_donor')));
  await env.withSecurityRulesDisabled(async (context) => {
    await setDoc(privateRef(context.firestore(), 'other'), {
      kind: 'individual', role: 'recipient',
    });
  });
  await assertSucceeds(setDoc(requestRef(other, 'partial'), {
    ...request, author: 'other', units: 3, urgency: 'normal',
  }));
  const partialId = 'partial_donor';
  await assertSucceeds(setDoc(offerRef(member, partialId), {
    ...offer, requestId: 'partial', author: 'other', requesterName: '',
  }));
  await assertSucceeds(updateDoc(offerRef(other, partialId), { status: 'accepted' }));
  const confirmPartial = (db, units, status) => {
    const batch = writeBatch(db);
    batch.update(offerRef(db, partialId), {
      status: 'confirmed', units, confirmedAt: serverTimestamp(),
    });
    batch.update(requestRef(db, 'partial'), {
      status, confirmedUnits: units, lastConfirmation: partialId,
    });
    return batch.commit();
  };
  await assertFails(confirmPartial(member, 1, 'open'));
  await assertFails(confirmPartial(other, 4, 'fulfilled'));
  await assertFails(confirmPartial(other, 1, 'fulfilled'));
  await assertSucceeds(confirmPartial(other, 1, 'open'));
  await assertFails(confirmPartial(other, 1, 'open'));
  assert.equal((await getDoc(requestRef(other, 'partial'))).data().confirmedUnits, 1);
  const settings = doc(member, 'memberPreferences', 'donor');
  await assertSucceeds(setDoc(settings, { alertGroup: 'O+', radius: 25 }));
  await assertSucceeds(updateDoc(settings, { emergency: false, normal: true, paused: true }));
  await assertFails(updateDoc(settings, { paused: 'true' }));
  await assertFails(updateDoc(doc(other, 'memberPreferences', 'donor'), { paused: false }));
  await assertFails(getDoc(doc(other, 'memberPreferences', 'donor')));
  await assertFails(setDoc(settings, { alertGroup: 'O+', radius: 5 }));
  const availability = writeBatch(member);
  const availableUntil = new Date(Date.now() + 3600000);
  availability.update(privateRef(member, 'donor'), {
    availability: 'today', availableUntil, updatedAt: serverTimestamp(),
  });
  availability.update(publicRef(member, 'donor'), { availability: 'today', availableUntil });
  await assertSucceeds(availability.commit());
  await env.withSecurityRulesDisabled(async (context) => {
    await deleteDoc(privateRef(context.firestore(), 'hospital'));
  });
  await assertFails(updateDoc(privateRef(member, 'donor'), { listed: false, updatedAt: serverTimestamp() }));
  await assertFails(deleteDoc(privateRef(member, 'donor')));

  const unlist = writeBatch(member);
  unlist.update(privateRef(member, 'donor'), { listed: false, updatedAt: serverTimestamp() });
  unlist.delete(publicRef(member, 'donor'));
  await assertSucceeds(unlist.commit());
  assert.equal((await getDoc(publicRef(guest, 'donor'))).exists(), false);
  await assertFails(setDoc(publicRef(member, 'donor'), listing));
  await assertSucceeds(deleteDoc(privateRef(member, 'donor')));

  const registerHospital = writeBatch(hospital);
  registerHospital.set(privateRef(hospital, 'hospital'), {
    ...donor, kind: 'hospital', bloodGroup: 'unknown', role: 'undecided',
    organizationName: 'Fixture Hospital', address: 'Hospital office fixture', phone: '+92210000000',
    showPhone: true, donationCount: null,
  });
  registerHospital.set(publicRef(hospital, 'hospital'), {
    ...listing, kind: 'hospital', name: 'Fixture Hospital', bloodGroup: 'unknown',
    address: 'Hospital office fixture', phone: '+92210000000', latitude: 24.9111, longitude: 67.0937,
    donationCount: null,
  });
  await assertSucceeds(registerHospital.commit());
  assert.equal((await getDoc(publicRef(guest, 'hospital'))).data().name, 'Fixture Hospital');
  console.log('Passed registration, active request queries, deadline extension, offers, partial and full confirmation, private chat and alert preferences.');
} finally {
  await env.cleanup();
}
