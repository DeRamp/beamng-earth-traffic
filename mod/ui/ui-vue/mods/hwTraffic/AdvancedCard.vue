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
      <p>{{ poolLine }}</p>
      <table class="hw-table" v-if="state.pool.kinds.length">
        <tr><th>Kind</th><th>In pool</th><th>Free</th></tr>
        <tr v-for="k in state.pool.kinds" :key="k.name">
          <td>{{ label(k.name) }}</td><td>{{ k.total }}</td><td>{{ k.free }}</td>
        </tr>
      </table>
      <p class="hw-warn" v-for="m in state.pool.missing" :key="m">{{ m }}</p>
      <BngButton label="Respawn pool" @click="set('respawnPool', true)" />

      <template v-if="cp">
        <label>Cars from</label>
        <div class="hw-row">
          <BngButton v-for="o in CARS" :key="o.id" :label="o.label" :disabled="o.id !== 'game' && !cp.packs.length"
            :accent="v.poolCars === o.id ? ACCENTS.primary : undefined" @click="set('poolCars', o.id)" />
        </div>
        <p class="hw-note" v-if="cp.packs.length">Traffic packs found: {{ cp.packs.map(p => `${p.name} (${p.cars} cars)`).join(", ") }}.</p>
        <p class="hw-note" v-else>No traffic packs installed. Packs that add vehicle groups, like Agent's Simplified Realistic Traffic, show up here.</p>
        <label>Regional cars</label>
        <div class="hw-row">
          <BngButton v-for="o in regionOpts" :key="o.id" :label="o.label"
            :accent="v.poolRegion === o.id ? ACCENTS.primary : undefined" @click="set('poolRegion', o.id)" />
        </div>
        <p class="hw-note">{{ regionLine }}</p>
      </template>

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
import { ACCENTS, BngButton, BngCard, BngCardHeading, BngSlider } from "@/common/components/base"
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
const cp = computed(() => state.value && state.value.carPool)
const CARS = [
  { id: "game", label: "Game's traffic cars" },
  { id: "packs", label: "Traffic packs" },
  { id: "both", label: "Both" },
]
const regionOpts = computed(() => {
  const c = cp.value
  const out = [{ id: "off", label: "Off" }, { id: "auto", label: "By location" }]
  if (c) for (const r of c.regions) out.push({ id: r, label: c.labels[r] || r })
  return out
})
const regionLine = computed(() => {
  const c = cp.value
  if (!c) return ""
  const r = v.value.poolRegion
  if (r === "off") return "Every car, wherever you drive."
  const here = c.hereLabel ? ` You are in ${c.hereLabel}.` : ""
  const pool = `Pool spawned for: ${c.poolRegionLabel}.`
  return r === "auto" ? `Cars from the region you are driving in; the pool changes when you move to another region.${here} ${pool}`
    : pool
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
