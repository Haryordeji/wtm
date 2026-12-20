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
  assert.equal(bridge.walkMinutes, walkMinutes(Math.round(bridge.meters)));
  assert.deepEqual(howFar(bayRidge, 'Brooklyn', stGeorge, 'Staten Island'), { meters: distanceMeters(bayRidge, stGeorge), walkMinutes: null });
  const land = distanceMeters(dumbo, greenpoint);
  assert.deepEqual(howFar(dumbo, 'Brooklyn', greenpoint, 'Brooklyn'), { meters: land, walkMinutes: walkMinutes(Math.round(land)) });
});

test('a walk is the walk of the distance as shown, rounded to the meter', () => {
  // 1,999.6 m shows as 2,000 m: a 33-minute walk, not the 32 of the unrounded meters.
  assert.equal(walkMinutes(1999.6), 32);
  assert.equal(walkMinutes(2000), 33);
  for (let k = 0; k < 200; k++) {
    const to = { lat: 40.7 + ((k * 37) % 100) / 2000, lng: -73.99 + ((k * 61) % 100) / 2000 };
    const far = howFar(dumbo, 'Brooklyn', to, k % 2 ? 'Manhattan' : 'Brooklyn');
    assert.equal(far.walkMinutes, walkMinutes(Math.round(far.meters)));
  }
});

test('a point is in the borough whose land it is on, or the nearest within 150 m', () => {
  // Points as the app sends them, rounded to 3 decimals.
  const sides: Array<[string, { lat: number; lng: number }, string | null]> = [
    ['East Village', { lat: 40.7265, lng: -73.9815 }, 'Manhattan'],
    ['Grand Street by the FDR', { lat: 40.713, lng: -73.978 }, 'Manhattan'],
    ['Kent Avenue, Williamsburg', { lat: 40.721, lng: -73.962 }, 'Brooklyn'],
    ['Gantry Plaza, Long Island City', { lat: 40.7454, lng: -73.9586 }, 'Queens'],
    ['1st Avenue and 116th Street', { lat: 40.796, lng: -73.933 }, 'Manhattan'],
    ['Exterior Street, by the Harlem River', { lat: 40.817, lng: -73.93 }, 'Bronx'],
    ['University Heights', { lat: 40.864, lng: -73.911 }, 'Bronx'],
    ['Fort Hamilton, by the Narrows', { lat: 40.608, lng: -74.026 }, 'Brooklyn'],
    ['Clifton, Staten Island', { lat: 40.618, lng: -74.07 }, 'Staten Island'],
    ['Hoboken', { lat: 40.745, lng: -74.03 }, null],
    ['Exchange Place, Jersey City', { lat: 40.716, lng: -74.033 }, null],
    ['Upper New York Bay', { lat: 40.66, lng: -74.05 }, null],
    // On the shores, where Manhattan's legal line runs (the QA review of 107a66d).
    ['Empire Stores, Dumbo', { lat: 40.704, lng: -73.995 }, 'Brooklyn'],
    ['Pier 2, Brooklyn Bridge Park', { lat: 40.7, lng: -73.999 }, 'Brooklyn'],
    ['Domino Park, Williamsburg', { lat: 40.715, lng: -73.969 }, 'Brooklyn'],
    ['North 6th Street pier, Williamsburg', { lat: 40.721, lng: -73.965 }, 'Brooklyn'],
    ['Hunters Point South Park', { lat: 40.742, lng: -73.962 }, 'Queens'],
    ['Hallets Point, Astoria', { lat: 40.776, lng: -73.937 }, 'Queens'],
    ['Roberto Clemente State Park', { lat: 40.855, lng: -73.921 }, 'Bronx'],
    ['Harlem River Drive at 155th Street', { lat: 40.83, lng: -73.935 }, 'Manhattan'],
    ['The Battery', { lat: 40.703, lng: -74.017 }, 'Manhattan'],
    // Filed with the side you'd walk from.
    ['Roosevelt Island, whose walkway goes to Astoria', { lat: 40.762, lng: -73.95 }, 'Queens'],
    ['Marble Hill, on the mainland', { lat: 40.876, lng: -73.91 }, 'Bronx'],
    ['Randalls Island', { lat: 40.792, lng: -73.925 }, 'Manhattan'],
  ];
  for (const [name, point, borough] of sides) assert.equal(boroughAt(point), borough, name);
});

test('far from any place, a walk across the water still goes over a bridge, or is none', () => {
  // Fort Hamilton has no place within 800 m: Staten Island across the Narrows is no walk.
  const fortHamilton = { lat: 40.608, lng: -74.026 };
  const theCoupe = { lat: 40.6288, lng: -74.0797 }; // Stapleton
  assert.equal(howFar(fortHamilton, boroughAt(fortHamilton), theCoupe, 'Staten Island').walkMinutes, null);
  // From Grand Street by the FDR, Williamsburg is over the bridge, not 15 minutes away.
  const grandStreet = { lat: 40.713, lng: -73.978 };
  const deuxChats = { lat: 40.7109, lng: -73.9677 };
  assert.ok(howFar(grandStreet, boroughAt(grandStreet), deuxChats, 'Brooklyn').walkMinutes! >= 40);
  // From Dumbo's waterfront, the Lower East Side is over the Manhattan Bridge, not 12 minutes away.
  const empireStores = { lat: 40.704, lng: -73.995 };
  const jeremys = { lat: 40.7077, lng: -74.0021 }; // South Street
  assert.ok(howFar(empireStores, boroughAt(empireStores), jeremys, 'Manhattan').walkMinutes! >= 25);
});
