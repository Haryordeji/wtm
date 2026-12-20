import { test } from 'node:test';
import assert from 'node:assert/strict';
import { boroughAt, howFar, onFootMeters } from './water.util';
import { distanceMeters, walkMinutes } from './geo.util';

// Venue and neighborhood positions from the venue data (rounded).
const dumbo = { lat: 40.7022, lng: -73.9885 };
const greenpoint = { lat: 40.7257, lng: -73.9523 };
const williamsburg = { lat: 40.7131, lng: -73.9545 };
const bayRidge = { lat: 40.6273, lng: -74.0274 };
const longIslandCity = { lat: 40.7533, lng: -73.938 };
const astoria = { lat: 40.7696, lng: -73.9144 };
const nurseBettie = { lat: 40.7189, lng: -73.987 }; // Lower East Side
const lucky = { lat: 40.7272, lng: -73.9798 }; // Alphabet City
const murrayHill = { lat: 40.7479, lng: -73.9757 };
const stGeorge = { lat: 40.6437, lng: -74.0736 }; // Staten Island, by the ferry
const mottHaven = { lat: 40.8087, lng: -73.9235 }; // the Bronx
const eastHarlem = { lat: 40.7986, lng: -73.9389 };
const inwood = { lat: 40.871, lng: -73.915 }; // W 218th St and Broadway
const keenans = { lat: 40.8792, lng: -73.9044 }; // Kingsbridge, the Bronx
const boxStreet = { lat: 40.737, lng: -73.957 }; // the north end of Greenpoint

const minutes = (m: number) => walkMinutes(m);

test('a walk across the East River goes over a bridge', () => {
  // Dumbo to the Lower East Side: 30 minutes as the crow flies, about 48 over the Manhattan Bridge.
  const crow = minutes(distanceMeters(dumbo, nurseBettie));
  assert.ok(crow >= 28 && crow <= 32, `as the crow flies: ${crow} min`);
  const dumboWalk = minutes(onFootMeters(dumbo, 'Brooklyn', nurseBettie, 'Manhattan'));
  assert.ok(dumboWalk >= 44 && dumboWalk <= 52, `Dumbo to Nurse Bettie: ${dumboWalk} min`);
  // Greenpoint to Alphabet City: 38 minutes as the crow flies, about 77 by the Williamsburg Bridge.
  const greenpointWalk = minutes(onFootMeters(greenpoint, 'Brooklyn', lucky, 'Manhattan'));
  assert.ok(greenpointWalk >= 70 && greenpointWalk <= 85, `Greenpoint to Lucky: ${greenpointWalk} min`);
  // Long Island City to Murray Hill, by the Queensboro Bridge, nearly on the way: 53 minutes to 60.
  const lic = minutes(onFootMeters(longIslandCity, 'Queens', murrayHill, 'Manhattan'));
  assert.ok(lic > minutes(distanceMeters(longIslandCity, murrayHill)) && lic <= 62, `Long Island City to Murray Hill: ${lic} min`);
});

test('a bridge that goes straight there costs little', () => {
  const straight = distanceMeters(williamsburg, nurseBettie);
  const walk = onFootMeters(williamsburg, 'Brooklyn', nurseBettie, 'Manhattan');
  assert.ok(walk < 1.25 * straight, `${Math.round(walk)} m against ${Math.round(straight)} m`);
});

test('either way round is the same walk', () => {
  assert.equal(Math.round(onFootMeters(dumbo, 'Brooklyn', nurseBettie, 'Manhattan')), Math.round(onFootMeters(nurseBettie, 'Manhattan', dumbo, 'Brooklyn')));
  assert.equal(Math.round(onFootMeters(astoria, 'Queens', mottHaven, 'Bronx')), Math.round(onFootMeters(mottHaven, 'Bronx', astoria, 'Queens')));
});

test('Randalls Island and the Harlem River are walkable', () => {
  assert.ok(Number.isFinite(onFootMeters(astoria, 'Queens', eastHarlem, 'Manhattan')));
  assert.ok(Number.isFinite(onFootMeters(astoria, 'Queens', mottHaven, 'Bronx')));
  // East Harlem to Mott Haven, over a Harlem River bridge: barely longer than the straight line.
  assert.ok(onFootMeters(eastHarlem, 'Manhattan', mottHaven, 'Bronx') < 1.3 * distanceMeters(eastHarlem, mottHaven));
});

test('no walk to Staten Island', () => {
  assert.equal(onFootMeters(bayRidge, 'Brooklyn', stGeorge, 'Staten Island'), Infinity);
  assert.equal(onFootMeters(stGeorge, 'Staten Island', nurseBettie, 'Manhattan'), Infinity);
  assert.equal(onFootMeters(mottHaven, 'Bronx', stGeorge, 'Staten Island'), Infinity);
});

test('Brooklyn and Queens share their bridges', () => {
  // North Greenpoint to Murray Hill: over the Pulaski to the Queensboro, about
  // 84 minutes, not round by the Williamsburg Bridge (about 134).
  const north = minutes(onFootMeters(boxStreet, 'Brooklyn', murrayHill, 'Manhattan'));
  assert.ok(north >= 75 && north <= 90, `Box Street to Murray Hill: ${north} min`);
  // Brooklyn reaches the Bronx the long way, through Queens and Randalls Island.
  const bronx = onFootMeters(greenpoint, 'Brooklyn', mottHaven, 'Bronx');
  assert.ok(Number.isFinite(bronx) && bronx >= distanceMeters(greenpoint, mottHaven));
});

test('Inwood to Kingsbridge over the Broadway Bridge', () => {
  const walk = minutes(onFootMeters(inwood, 'Manhattan', keenans, 'Bronx'));
  assert.ok(walk <= minutes(distanceMeters(inwood, keenans)) + 3, `Inwood to Keenan's: ${walk} min`);
});

test('the same borough, Brooklyn and Queens, or an unknown side: the straight line', () => {
  assert.equal(onFootMeters(dumbo, 'Brooklyn', greenpoint, 'Brooklyn'), distanceMeters(dumbo, greenpoint));
  assert.equal(onFootMeters(greenpoint, 'Brooklyn', longIslandCity, 'Queens'), distanceMeters(greenpoint, longIslandCity));
  assert.equal(onFootMeters(dumbo, null, nurseBettie, 'Manhattan'), distanceMeters(dumbo, nurseBettie));
  assert.equal(onFootMeters(dumbo, 'Brooklyn', nurseBettie, undefined), distanceMeters(dumbo, nurseBettie));
});

test('how far a place is: the way over the bridge and its walk, or as the crow flies and no walk', () => {
  const bridge = howFar(dumbo, 'Brooklyn', nurseBettie, 'Manhattan');
  assert.equal(bridge.meters, onFootMeters(dumbo, 'Brooklyn', nurseBettie, 'Manhattan'));
  assert.equal(bridge.walkMinutes, walkMinutes(bridge.meters));
  assert.deepEqual(howFar(bayRidge, 'Brooklyn', stGeorge, 'Staten Island'), { meters: distanceMeters(bayRidge, stGeorge), walkMinutes: null });
  assert.deepEqual(howFar(dumbo, 'Brooklyn', greenpoint, 'Brooklyn'), { meters: distanceMeters(dumbo, greenpoint), walkMinutes: walkMinutes(distanceMeters(dumbo, greenpoint)) });
});

test('a point is in the borough most of the venues around it are in', () => {
  // About 11 m per 0.0001 degree of latitude.
  const venue = (dLat: number, borough: string | null) => ({ latitude: dumbo.lat + dLat, longitude: dumbo.lng, borough });
  assert.equal(boroughAt(dumbo, [venue(0.001, 'Brooklyn'), venue(0.002, 'Brooklyn'), venue(0.0005, 'Manhattan')]), 'Brooklyn');
  // A tie goes to the nearest.
  assert.equal(boroughAt(dumbo, [venue(0.002, 'Brooklyn'), venue(0.0005, 'Manhattan')]), 'Manhattan');
  // Only the five nearest vote, and only within 800 m (0.0072 degrees is about 800 m).
  assert.equal(
    boroughAt(dumbo, [venue(0.001, 'Manhattan'), venue(0.0011, 'Manhattan'), venue(0.0012, 'Manhattan'), venue(0.002, 'Brooklyn'), venue(0.0021, 'Brooklyn'), venue(0.0022, 'Brooklyn'), venue(0.0023, 'Brooklyn')]),
    'Manhattan'
  );
  // With none that close, the nearest within 3 km (0.009 degrees is about 1 km).
  assert.equal(boroughAt(dumbo, [venue(0.009, 'Brooklyn'), venue(0.02, 'Manhattan')]), 'Brooklyn');
  assert.equal(boroughAt(dumbo, [venue(0.03, 'Brooklyn')]), null);
  assert.equal(boroughAt(dumbo, [venue(0.001, null)]), null);
  assert.equal(boroughAt(dumbo, []), null);
});
