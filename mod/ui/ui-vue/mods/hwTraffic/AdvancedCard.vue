<!-- "Traffic" pause menu tab, Advanced: the numbers behind the Quality preset, the car pool and what is drawn now.
     Changing a preset number makes the preset Custom; picking a preset on the Traffic page resets them. Saved at once. -->
<template>
  <BngCard class="hw-card">
    <BngCardHeading type="ribbon">Advanced</BngCardHeading>
    <div class="hw-body" v-if="state">
      <p class="hw-note">Quality: {{ state.preset }}. Changing a number here makes it Custom.</p>
      <div class="hw-row" v-if="!confirmReset">
        <BngButton label="Reset all to defaults" @click="confirmReset = true" />
      </div>
      <template v-else>
        <p>Reset every traffic setting to its default?</p>
        <div class="hw-row">
          <BngButton label="Reset" @click="set('resetDefaults', true); confirmReset = false" />
          <BngButton label="Cancel" @click="confirmReset = false" />
        </div>
      </template>

      <BngCardHeading>Physics cars</BngCardHeading>
      <label>Near you on highways: {{ v.realSlots }}</label>
      <BngSlider :min="5" :max="10" :step="1" :modelValue="v.realSlots" @update:modelValue="x => (last['realSlots'] = x)" @change="x => set('realSlots', num(x, 'realSlots'))" />
      <label>Spares ready to swap in: {{ v.standby }}</label>
      <BngSlider :min="0" :max="4" :step="1" :modelValue="v.standby" @update:modelValue="x => (last['standby'] = x)" @change="x => set('standby', num(x, 'standby'))" />
      <label>Game traffic on other roads: {{ v.worldMax }}</label>
      <BngSlider :min="0" :max="10" :step="1" :modelValue="v.worldMax" @update:modelValue="x => (last['worldMax'] = x)" @change="x => set('worldMax', num(x, 'worldMax'))" />
      <label>Game traffic while you're on a highway: {{ v.worldNearHighway }}</label>
      <BngSlider :min="0" :max="10" :step="1" :modelValue="v.worldNearHighway" @update:modelValue="x => (last['worldNearHighway'] = x)"
        @change="x => set('worldNearHighway', num(x, 'worldNearHighway'))" />
      <p class="hw-note">All of these share 10 physics cars. Fewer than 5 near you lets you bump into model cars.</p>

      <BngCardHeading>Distant traffic</BngCardHeading>
      <label>Model cars: up to {{ v.puppetCap }}</label>
      <BngSlider :min="10" :max="300" :step="10" :modelValue="v.puppetCap" @update:modelValue="x => (last['puppetCap'] = x)"
        @change="x => set('puppetCap', num(x, 'puppetCap'))" />
      <label>Model cars out to: {{ Math.round(v.puppetRange_m || 0) }} m</label>
      <BngSlider :min="150" :max="600" :step="25" :modelValue="v.puppetRange_m" @update:modelValue="x => (last['puppetRange_m'] = x)" @change="x => set('puppetRange_m', num(x, 'puppetRange_m'))" />
      <label>Far cars and lights: up to {{ v.impostorCap }}</label>
      <BngSlider :min="0" :max="5000" :step="100" :modelValue="v.impostorCap" @update:modelValue="x => (last['impostorCap'] = x)"
        @change="x => set('impostorCap', num(x, 'impostorCap'))" />
      <label>Far cars out to, day: {{ km(v.impostorRangeDay_m) }}</label>
      <BngSlider :min="1000" :max="10000" :step="500" :modelValue="v.impostorRangeDay_m"
        @update:modelValue="x => (last['impostorRangeDay_m'] = x)" @change="x => set('impostorRangeDay_m', num(x, 'impostorRangeDay_m'))" />
      <label>Far cars out to, night: {{ km(v.impostorRangeNight_m) }}</label>
      <BngSlider :min="1000" :max="10000" :step="500" :modelValue="v.impostorRangeNight_m"
        @update:modelValue="x => (last['impostorRangeNight_m'] = x)" @change="x => set('impostorRangeNight_m', num(x, 'impostorRangeNight_m'))" />

      <BngCardHeading>Frame rate</BngCardHeading>
      <label>Draw less below: {{ fps }} fps</label>
      <BngSlider :min="30" :max="144" :step="1" :modelValue="fps" @update:modelValue="x => (last['autoTargetFrame_ms'] = x)" @change="x => set('autoTargetFrame_ms', 1000 / num(x, 'autoTargetFrame_ms'))" />
      <p class="hw-note" v-if="v.autoEnabled">Now {{ nowFps }} fps, distant traffic at {{ Math.round((state.autoScale || 1) * 100) }}%.</p>
      <p class="hw-note" v-else>Off: turn on "Draw less when FPS drops" on the Traffic page.</p>

      <BngCardHeading>Car pool</BngCardHeading>
      <label>Cars in the pool: {{ v.poolSize }}</label>
      <BngSlider :min="11" :max="40" :step="1" :modelValue="v.poolSize" @update:modelValue="x => (last['poolSize'] = x)"
        @change="x => set('poolSize', num(x, 'poolSize'))" />
      <p class="hw-note">Parked cars that get swapped in. More means more variety and more memory.</p>

      <label>Cars from: {{ v.poolCars === "pack" ? "Installed traffic packs" : "The game's traffic cars" }}</label>
      <div class="hw-row">
        <BngButton label="Game's traffic cars" :disabled="v.poolCars !== 'pack'" @click="set('poolCars', 'game')" />
        <BngButton v-if="packs.length" label="Traffic packs" :disabled="v.poolCars === 'pack'" @click="set('poolCars', 'pack')" />
      </div>
      <p class="hw-note" v-if="!packs.length">No traffic packs found. Packs with vehicle groups (like Agent's Simplified
        Realistic Traffic) show up here once installed.</p>
      <template v-else-if="v.poolCars === 'pack'">
        <label>Pack: {{ v.poolGroup || "All packs found" }}</label>
        <div class="hw-row">
          <BngButton label="All" :disabled="!v.poolGroup" @click="set('poolGroup', '')" />
          <BngButton v-for="g in packs" :key="g.name" :label="g.name + ' (' + g.cars + ')'" :disabled="v.poolGroup === g.name"
            @click="set('poolGroup', g.name)" />
        </div>
        <p class="hw-note">{{ src.fromPack || 0 }} of {{ state.pool.total }} pool cars come from a pack. Kinds a pack
          lacks use the game's cars.</p>
      </template>

      <label>Region: {{ regionLine }}</label>
      <div class="hw-row">
        <BngButton label="Any" :disabled="v.poolRegion === 'any'" @click="set('poolRegion', 'any')" />
        <BngButton label="Where I'm driving" :disabled="v.poolRegion === 'auto'" @click="set('poolRegion', 'auto')" />
        <BngButton v-for="r in REGIONS" :key="r[0]" :label="r[1]" :disabled="v.poolRegion === r[0]" @click="set('poolRegion', r[0])" />
      </div>
      <p class="hw-note">"Where I'm driving" switches the pool when you reach another part of the world (BeamNG.Earth).</p>

      <label>Mix</label>
      <template v-for="m in MIX" :key="m[0]">
        <label>{{ m[1] }}: {{ Math.round((v[m[0]] ?? 1) * 100) }}%</label>
        <BngSlider :min="0" :max="3" :step="0.25" :modelValue="v[m[0]] ?? 1" @update:modelValue="x => (last[m[0]] = x)"
          @change="x => set(m[0], num(x, m[0]))" />
      </template>
      <p class="hw-note">Every kind keeps at least one car, so a swap always finds a stand-in.</p>
      <p>{{ poolLine }}</p>
      <table class="hw-table" v-if="state.pool.kinds.length">
        <tr><th>Kind</th><th>In pool</th><th>Free</th></tr>
        <tr v-for="k in state.pool.kinds" :key="k.name">
          <td>{{ label(k.name) }}</td><td>{{ k.total }}</td><td>{{ k.free }}</td>
        </tr>
      </table>
      <p class="hw-warn" v-for="m in state.pool.missing" :key="m">{{ m }}</p>
      <BngButton label="Respawn pool" @click="set('respawnPool', true)" />

      <BngCardHeading>Drawn now</BngCardHeading>
      <table class="hw-table">
        <tr><th>Level</th><th>Cars</th><th>Cap</th><th>Range</th><th>Max</th></tr>
        <tr v-for="l in state.lods" :key="l.name">
          <td>{{ l.name }}</td><td>{{ l.now ?? "-" }}</td><td>{{ l.cap ?? "-" }}</td>
          <td>{{ km(l.range) }}</td><td>{{ km(l.maxRange) }}</td>
        </tr>
      </table>
      <p class="hw-note">Nearest cars fill each cap first, so ranges shrink in heavy traffic.</p>
    </div>
  </BngCard>
</template>

<script setup>
import { computed, ref } from "vue"
import { BngButton, BngCard, BngCardHeading, BngSlider } from "@/common/components/base"
import { useTraffic, KIND_LABEL } from "./useTraffic.js"

const { state, set } = useTraffic()
const confirmReset = ref(false)
// the slider's change event may not carry the value: keep the last one it reported
const last = {}
const num = (x, k) => (typeof x === "number" ? x : last[k])
const v = computed(() => (state.value && state.value.values) || {})
const label = n => KIND_LABEL[n] || n
const km = m => ((m || 0) / 1000).toFixed(1) + " km"
const fps = computed(() => Math.round(1000 / (v.value.autoTargetFrame_ms || 16.7)))
const nowFps = computed(() => (state.value && state.value.frameMs > 0 ? Math.round(1000 / state.value.frameMs) : "-"))
const REGIONS = [["NA", "North America"], ["EU", "Europe"], ["JP", "Japan"], ["OC", "Australia / NZ"]]
const REGION_NAME = { NA: "North America", EU: "Europe", JP: "Japan", OC: "Australia / NZ", KR: "Korea", CN: "China",
  LA: "Latin America", ME: "Middle East", RU: "Russia", IN: "India", SEA: "Southeast Asia", AF: "Africa" }
const MIX = [["poolMixCars", "Cars"], ["poolMixSuvs", "SUVs"], ["poolMixPickups", "Pickups"], ["poolMixVans", "Vans"]]
const src = computed(() => (state.value && state.value.pool && state.value.pool.source) || {})
const packs = computed(() => src.value.groups || [])
const regionLine = computed(() => {
  const r = v.value.poolRegion
  if (r === "auto") return `where you're driving (${REGION_NAME[src.value.here] || "not known yet"})`
  if (!r || r === "any") return "any"
  return REGION_NAME[r] || r
})
const poolLine = computed(() => {
  const p = state.value && state.value.pool
  if (!p) return ""
  if (p.state === "spawning") return `Spawning: ${p.spawned} so far...`
  if (p.state === "idle") return "Spawns when you reach a highway."
  if (p.state === "released") return "Deleted. Press Respawn pool to bring it back."
  return `${p.total} cars ready${p.failed ? `, ${p.failed} failed to spawn` : ""}.`
})
</script>

<style scoped lang="scss">
.hw-card { width: 100%; }
.hw-body { padding: 1em; display: flex; flex-direction: column; gap: 0.5em; }
.hw-note { opacity: 0.7; font-size: 0.9em; }
.hw-row { display: flex; flex-wrap: wrap; gap: 0.5em; }
.hw-warn { color: #ffb84d; font-size: 0.9em; }
.hw-table { border-collapse: collapse; }
.hw-table th, .hw-table td { text-align: left; padding: 0.15em 1em 0.15em 0; }
</style>
