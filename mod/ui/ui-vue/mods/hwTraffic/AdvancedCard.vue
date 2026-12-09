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

      <!-- 2026-12-07 (Aidan: "make it make more sense to the average player"): the car pool as the player sees it,
           the cars close traffic turns into; pool size, kinds table and respawn are details or on the Debug page -->
      <BngCardHeading>Nearby cars</BngCardHeading>
      <p class="hw-note">Distant traffic is drawn simply. Close up it turns into real cars you can crash into. Changes
        apply right away: parked cars are swapped a few at a time.</p>

      <label>Car models</label>
      <div class="hw-row" v-if="packs.length">
        <BngButton label="Built-in" :disabled="cars === 'game'" @click="set('poolCars', 'game')" />
        <BngButton :label="packLabel" :disabled="cars === 'pack'" @click="set('poolCars', 'pack')" />
      </div>
      <p class="hw-note" v-if="!packs.length">Using the game's built-in traffic cars. Install a traffic car pack (like
        Agent's Simplified Realistic Traffic) for more models.</p>
      <p class="hw-note" v-else-if="cars === 'pack'">{{ src.fromPack || 0 }} of {{ state.pool.total }} come from the
        pack; types it doesn't have use built-in cars. Pack cars can take a moment longer to appear.</p>

      <label>Match local cars</label>
      <div class="hw-row">
        <BngButton label="On (follows where you drive)" :disabled="v.poolRegion === 'auto'" @click="set('poolRegion', 'auto')" />
        <BngButton label="Off (cars from everywhere)" :disabled="v.poolRegion === 'any'" @click="set('poolRegion', 'any')" />
      </div>
      <p class="hw-note">{{ regionLine }}</p>

      <p>{{ poolLine }}</p>

      <BngButton :label="more ? 'Fewer options' : 'More options'" @click="more = !more" />
      <template v-if="more">
        <label>Region</label>
        <div class="hw-row">
          <BngButton v-for="r in REGIONS" :key="r[0]" :label="r[1]" :disabled="v.poolRegion === r[0]" @click="set('poolRegion', r[0])" />
        </div>
        <p class="hw-note">Always use one region's cars, wherever you drive.</p>

        <template v-if="packs.length && cars === 'pack'">
          <label>Pack car lists</label>
          <div class="hw-pick" v-for="g in packs" :key="g.name">
            <span class="hw-pick-name">{{ g.name }}</span>
            <BngButton v-for="st in STEPS" :key="st[0]" :label="st[1]" :disabled="near(g.w, st[0])"
              @click="set('poolGroupWeight', g.name + '=' + st[0])" />
          </div>
          <p class="hw-note">How often each list's cars show up. Rare is about 1 in 10 of Common.</p>

          <BngButton :label="choose ? 'Hide car list' : 'Choose cars (' + carRows.length + ')'" @click="choose = !choose" />
          <template v-if="choose">
            <div class="hw-row">
              <BngButton v-for="t in TYPES" :key="t[0]" :label="t[1]" :disabled="typeFilter === t[0]" @click="typeFilter = t[0]" />
            </div>
            <div class="hw-cars">
              <div class="hw-car" v-for="c in shownCars" :key="c.key" :class="{ off: c.w === 0 }">
                <img :src="c.preview" alt="" @error="e => (e.target.style.visibility = 'hidden')" />
                <div class="hw-car-name">{{ c.name }}</div>
                <div class="hw-note">{{ typeLabel(c.kind) }}<span v-if="c.trims > 1"> · {{ c.trims }} versions</span></div>
                <div class="hw-row">
                  <BngButton v-for="st in STEPS" :key="st[0]" :label="st[1]" :disabled="near(c.w, st[0])"
                    @click="set('poolPick', c.key + '=' + st[0])" />
                </div>
              </div>
            </div>
            <BngButton label="Reset all cars to Common" :disabled="!v.poolPicks && !v.poolGroupMix"
              @click="set('resetPoolPicks', true)" />
          </template>
        </template>

        <label>Traffic types</label>
        <template v-for="m in MIX" :key="m[0]">
          <label>{{ m[1] }}: {{ amount(v[m[0]]) }}</label>
          <BngSlider :min="0" :max="3" :step="0.5" :modelValue="v[m[0]] ?? 1" @update:modelValue="x => (last[m[0]] = x)"
            @change="x => set(m[0], num(x, m[0]))" />
        </template>
        <div class="hw-row">
          <BngButton label="Reset types to default" :disabled="mixIsDefault" @click="set('resetPoolMix', true)" />
        </div>
        <p class="hw-note">Every type still shows up at least once.</p>

        <label>Number of nearby cars: {{ v.poolSize }}</label>
        <BngSlider :min="11" :max="40" :step="1" :modelValue="v.poolSize" @update:modelValue="x => (last['poolSize'] = x)"
          @change="x => set('poolSize', num(x, 'poolSize'))" />
        <p class="hw-note">More means more variety and more memory. Lower it if the game stutters.</p>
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
import { BngButton, BngCard, BngCardHeading, BngSlider } from "@/common/components/base"
import { useTraffic } from "./useTraffic.js"

const { state, set } = useTraffic()
const confirmReset = ref(false)
// the slider's change event may not carry the value: keep the last one it reported
const last = {}
const num = (x, k) => (typeof x === "number" ? x : last[k])
const v = computed(() => (state.value && state.value.values) || {})
const km = m => ((m || 0) / 1000).toFixed(1) + " km"
const fps = computed(() => Math.round(1000 / (v.value.autoTargetFrame_ms || 16.7)))
const nowFps = computed(() => (state.value && state.value.frameMs > 0 ? Math.round(1000 / state.value.frameMs) : "-"))
const more = ref(false)
const choose = ref(false)
const typeFilter = ref("all")
const STEPS = [[0, "Off"], [0.1, "Rare"], [0.5, "Medium"], [1, "Common"]]
const near = (w, x) => Math.abs((w ?? 1) - x) < 0.01
const TYPE_OF = { sedan: "cars", sedan_full: "cars", sedan_hatch: "cars", sedan_wagon: "cars", suv: "suvs", suv_cross: "suvs",
  pickup: "pickups", pickup_crew: "pickups", van: "vans", van_mini: "vans" }
const TYPES = [["all", "All"], ["cars", "Cars"], ["suvs", "SUVs"], ["pickups", "Pickups"], ["vans", "Vans"]]
const TYPE_NAME = { sedan: "Sedan", sedan_full: "Large sedan", sedan_hatch: "Small car", sedan_wagon: "Wagon", suv: "SUV",
  suv_cross: "Crossover", pickup: "Pickup", pickup_crew: "Pickup", van: "Van", van_mini: "Minivan" }
const typeLabel = k => TYPE_NAME[k] || k
const mixIsDefault = computed(() => MIX.every(m => (v.value[m[0]] ?? 1) === 1))
const REGIONS = [["NA", "North America"], ["EU", "Europe"], ["JP", "Japan"], ["OC", "Australia / NZ"]]
const REGION_NAME = { NA: "North America", EU: "Europe", JP: "Japan", OC: "Australia / NZ", KR: "Korea", CN: "China",
  LA: "Latin America", ME: "Middle East", RU: "Russia", IN: "India", SEA: "Southeast Asia", AF: "Africa" }
const MIX = [["poolMixCars", "Cars"], ["poolMixSuvs", "SUVs"], ["poolMixPickups", "Pickups"], ["poolMixVans", "Vans"]]
const src = computed(() => (state.value && state.value.pool && state.value.pool.source) || {})
const packs = computed(() => src.value.groups || [])
const carRows = computed(() => src.value.cars || [])
const shownCars = computed(() => carRows.value.filter(c => typeFilter.value === "all" || TYPE_OF[c.kind] === typeFilter.value))
// what "Car models" is now: 'auto' (the default) = the pack when one is installed
const cars = computed(() => (v.value.poolCars === "auto" ? (packs.value.length ? "pack" : "game") : v.value.poolCars))
const packLabel = computed(() => (packs.value.length === 1 ? packs.value[0].name : "Traffic pack"))
const amount = x => ({ 0: "Fewest", 0.5: "Fewer", 1: "Default", 1.5: "More", 2: "Many more", 2.5: "Lots", 3: "Most" }[x ?? 1] || "Default")
const regionLine = computed(() => {
  const r = v.value.poolRegion
  const fb = src.value.fallback || 0
  const other = fb ? ` ${fb} of them have no local version, so they come from other regions.` : ""
  if (r === "auto") {
    if (!src.value.here) return "Works on BeamNG.Earth maps; changes about 30 s after you drive into another part of the world."
    return `Now: ${REGION_NAME[src.value.here] || src.value.here}.${other}`
  }
  if (!r || r === "any") return "Cars from every region."
  return `Always ${REGION_NAME[r] || r}.${other}`
})
const poolLine = computed(() => {
  const p = state.value && state.value.pool
  if (!p) return ""
  if (p.state === "spawning") return `Spawning: ${p.spawned} so far...`
  if (p.state === "idle") return "Spawns when you reach a highway."
  if (p.state === "released") return "Deleted. Press Respawn pool to bring it back."
  return `${p.total} cars ready.` + (p.failed ? ` ${p.failed} failed to load (see the Debug page).` : "")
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
.hw-pick { display: flex; align-items: center; gap: 0.4em; flex-wrap: wrap; }
.hw-pick-name { min-width: 7em; }
.hw-cars { display: grid; grid-template-columns: repeat(auto-fill, minmax(13em, 1fr)); gap: 0.6em; max-height: 32em; overflow-y: auto; }
.hw-car { background: rgba(255, 255, 255, 0.05); border-radius: 4px; padding: 0.4em; }
.hw-car.off { opacity: 0.45; }
.hw-car img { width: 100%; aspect-ratio: 16 / 9; object-fit: cover; border-radius: 3px; background: rgba(0, 0, 0, 0.3); }
.hw-car-name { font-size: 0.95em; margin-top: 0.2em; }
</style>
