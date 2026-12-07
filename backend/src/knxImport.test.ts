import assert from "node:assert/strict";
import { test } from "node:test";
import { parseKnxExport } from "./knxImport";

const etsPlainXml = `<?xml version="1.0" encoding="utf-8"?>
<GroupAddress-Export>
  <GroupRange Name="Verlichting" RangeStart="1" RangeEnd="2047">
    <GroupRange Name="Woonkamer" RangeStart="1" RangeEnd="255">
      <GroupAddress Name="Spot bank On/Off" Address="1/1/1" DPTs="DPST-1-1" Description="1.1.10 A1" />
      <GroupAddress Name="Spot bank Status" Address="1/1/2" DPTs="DPST-1-1" Description="1.1.10 A1" />
      <GroupAddress Name="Spot bank Brightness" Address="1/1/3" DPTs="DPST-5-1" Description="1.1.10 A1" />
      <GroupAddress Name="Spot bank Brightness Status" Address="1/1/4" DPTs="DPST-5-1" Description="1.1.10 A1" />
      <GroupAddress Name="Plafond On/Off" Address="1/1/10" DPTs="DPST-1-1" Description="1.1.10 A2" />
      <GroupAddress Name="Plafond Status" Address="1/1/11" DPTs="DPST-1-1" Description="1.1.10 A2" />
    </GroupRange>
    <GroupRange Name="Keuken" RangeStart="1" RangeEnd="255">
      <GroupAddress Name="Keuken Spot On/Off" Address="1/2/1" DPTs="DPST-1-1" />
      <GroupAddress Name="Keuken Spot Status" Address="1/2/2" DPTs="DPST-1-1" />
    </GroupRange>
  </GroupRange>
</GroupAddress-Export>`;

const archieXml = `<?xml version="1.0" encoding="utf-8"?>
<GroupAddress-Export>
  <GroupRange Name="Verlichting" RangeStart="1" RangeEnd="2047">
    <GroupRange Name="0.3 woonkamer" RangeStart="1" RangeEnd="255">
      <GroupAddress Name="0.3 woonkamer spots bank 1b aan/uit" Address="1/3/1" DPTs="DPST-1-1" Description="1.1.14 A1" />
      <GroupAddress Name="0.3 woonkamer spots bank 1b status" Address="1/3/2" DPTs="DPST-1-1" Description="1.1.14 A1" />
      <GroupAddress Name="0.3 woonkamer spots bank 1b dimwaarde" Address="1/3/3" DPTs="DPST-5-1" Description="1.1.14 A1" />
    </GroupRange>
  </GroupRange>
</GroupAddress-Export>`;

test("plain ETS XML: DPT + Description clusters set/status into devices", () => {
  const r = parseKnxExport(etsPlainXml);
  assert.equal(r.stats.addresses, 8);
  assert.ok(r.stats.devices >= 3, `expected >=3 devices, got ${r.stats.devices}`);

  const rooms = r.floors.flatMap((f) => f.rooms);
  const woon = rooms.find((x) => /woonkamer/i.test(x.name));
  assert.ok(woon, "woonkamer room from middle group");
  const dimmer = woon!.devices.find((d) => d["type"] === "light_dimmer");
  assert.ok(dimmer, "spot bank dimmer");
  const ga = dimmer!["ga"] as Record<string, string>;
  assert.equal(ga["switch"], "1/1/1");
  assert.equal(ga["switch_status"], "1/1/2");
  assert.equal(ga["dim_value"], "1/1/3");
  assert.equal(ga["dim_status"], "1/1/4");

  const plafond = woon!.devices.find(
    (d) => d["type"] === "light_switch" && /plafond/i.test(String(d["name"]))
  );
  assert.ok(plafond);
  const pga = plafond!["ga"] as Record<string, string>;
  assert.equal(pga["switch"], "1/1/10");
  assert.equal(pga["switch_status"], "1/1/11");

  const keuken = rooms.find((x) => /keuken/i.test(x.name));
  assert.ok(keuken);
  assert.ok(keuken!.devices.some((d) => d["type"] === "light_switch"));
});

test("Archie-prefixed names still import as before", () => {
  const r = parseKnxExport(archieXml);
  assert.equal(r.stats.devices, 1);
  const room = r.floors[0]?.rooms[0];
  assert.ok(room);
  assert.match(room!.code, /^0\.3/);
  const d = room!.devices[0]!;
  assert.equal(d["type"], "light_dimmer");
  const ga = d["ga"] as Record<string, string>;
  assert.equal(ga["switch"], "1/3/1");
  assert.equal(ga["switch_status"], "1/3/2");
  assert.equal(ga["dim_value"], "1/3/3");
});

test("two DPT1 without status keyword: lower address = set, higher = status", () => {
  const xml = `<?xml version="1.0" encoding="utf-8"?>
<GroupAddress-Export>
  <GroupRange Name="Lights">
    <GroupRange Name="Office">
      <GroupAddress Name="Desk" Address="2/0/5" DPTs="DPST-1-1" Description="ch1" />
      <GroupAddress Name="Desk" Address="2/0/6" DPTs="DPST-1-1" Description="ch1" />
    </GroupRange>
  </GroupRange>
</GroupAddress-Export>`;
  const r = parseKnxExport(xml);
  assert.equal(r.stats.devices, 1);
  const ga = r.floors[0]!.rooms[0]!.devices[0]!["ga"] as Record<string, string>;
  assert.equal(ga["switch"], "2/0/5");
  assert.equal(ga["switch_status"], "2/0/6");
});

test("Lumento WHITE [W]/[C] Precise dimming → rgbw_ww tunable_white", () => {
  const xml = `<?xml version="1.0" encoding="utf-8"?>
<GroupAddress-Export>
  <GroupRange Name="Verlichting">
    <GroupRange Name="Slaapkamer">
      <GroupAddress Name="Koof [W] Precise Dimming" Address="3/1/10" DPTs="DPST-5-1" />
      <GroupAddress Name="Koof [C] Precise Dimming" Address="3/1/11" DPTs="DPST-5-1" />
      <GroupAddress Name="Koof On/Off" Address="3/1/12" DPTs="DPST-1-1" />
    </GroupRange>
  </GroupRange>
</GroupAddress-Export>`;
  const r = parseKnxExport(xml);
  const rooms = r.floors.flatMap((f) => f.rooms);
  const room = rooms.find((x) => /slaapkamer/i.test(x.name));
  assert.ok(room, "slaapkamer room");
  const cct = room!.devices.find((d) => d["type"] === "rgbw_ww");
  assert.ok(cct, "expected rgbw_ww from WW/CW channels");
  const ga = cct!["ga"] as Record<string, string>;
  assert.equal(ga["ww"], "3/1/10");
  assert.equal(ga["cw"], "3/1/11");
  const cfg = cct!["rgbwWw"] as { mode: string; twControl?: string };
  assert.equal(cfg.mode, "tunable_white");
  assert.equal(cfg.twControl, "ww_cw");
  assert.ok(
    r.review.rgbwGroups.some((x) => /ww\/cw|cw\/ww/i.test(x.reason) || x.reason.includes("ww")),
    `expected rgbw review entry, got ${JSON.stringify(r.review.rgbwGroups)}`
  );
});

test("warmwit/koudwit DPT5 still clusters as tunable_white", () => {
  const xml = `<?xml version="1.0" encoding="utf-8"?>
<GroupAddress-Export>
  <GroupRange Name="Verlichting">
    <GroupRange Name="Badkamer">
      <GroupAddress Name="Spiegel warmwit" Address="4/2/1" DPTs="DPST-5-1" />
      <GroupAddress Name="Spiegel koudwit" Address="4/2/2" DPTs="DPST-5-1" />
    </GroupRange>
  </GroupRange>
</GroupAddress-Export>`;
  const r = parseKnxExport(xml);
  const room = r.floors.flatMap((f) => f.rooms).find((x) => /badkamer/i.test(x.name));
  assert.ok(room);
  const cct = room!.devices.find((d) => d["type"] === "rgbw_ww");
  assert.ok(cct);
  const ga = cct!["ga"] as Record<string, string>;
  assert.equal(ga["ww"], "4/2/1");
  assert.equal(ga["cw"], "4/2/2");
  assert.equal((cct!["rgbwWw"] as { mode: string }).mode, "tunable_white");
});
