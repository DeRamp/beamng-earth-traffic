<!-- "Traffic" pause menu tab, Debug: debug windows, car matching switches and swap statistics. For testing, not play. -->
<template>
  <BngCard class="hw-card">
    <BngCardHeading type="ribbon">Debug</BngCardHeading>
    <div class="hw-body" v-if="state">
      <BngSwitch :modelValue="!!v.debugMode" @update:modelValue="x => set('debugMode', x)">Debug mode</BngSwitch>
      <p class="hw-note">Costs FPS. Leave off to play.</p>
      <template v-if="v.debugMode">
        <BngSwitch :modelValue="!!v.showUI" @update:modelValue="x => set('showUI', x)">Debug window</BngSwitch>
        <BngSwitch :modelValue="!!v.showMap" @update:modelValue="x => set('showMap', x)">Traffic map</BngSwitch>
        <BngSwitch :modelValue="!!v.showOverlays" @update:modelValue="x => set('showOverlays', x)">Labels on cars</BngSwitch>
      </template>

      <BngCardHeading>Soft body driving</BngCardHeading>
      <BngSwitch :modelValue="v.realDrive !== 'path'" @update:modelValue="x => set('realDrive', x ? 'traffic' : 'path')">
        {{ v.realDrive === 'path' ? "Our routes" : "Game traffic mode" }}
      </BngSwitch>
      <p class="hw-note">On: the game's traffic AI drives soft bodies. Off: they follow the mod's routes.</p>

      <BngCardHeading>Model car motion (test)</BngCardHeading>
      <BngSwitch :modelValue="v.movingModels !== false" @update:modelValue="x => set('movingModels', x)">
        Mark model cars as moving
      </BngSwitch>
      <p class="hw-note">On: model cars are drawn like the game's own moving objects (smoother). Off: as in 0.14.0.
        Switching remakes the model cars (a short hitch).</p>

      <BngCardHeading>Semi trucks (dev)</BngCardHeading>
      <BngSwitch :modelValue="!!v.semis" @update:modelValue="x => set('semis', x)">Semi trucks</BngSwitch>
      <p class="hw-note">Dev feature, still being tested. Off: trucks in the traffic data drive as cars.
        Semis already on the road stay until they leave; Respawn pool for a clean start.</p>

      <BngCardHeading>Car matching</BngCardHeading>
      <BngSwitch :modelValue="!!v.matchCars" @update:modelValue="x => set('matchCars', x)">
        Swap in the same kind of car
      </BngSwitch>
      <label>Match: {{ strictLabel }} ({{ (v.matchMaxCost || 0).toFixed(1) }})</label>
      <BngSlider :min="1" :max="8" :step="0.5" :modelValue="v.matchMaxCost" @update:modelValue="x => (last['matchMaxCost'] = x)" @change="x => set('matchMaxCost', num(x, 'matchMaxCost'))" />
      <BngSwitch :modelValue="!!v.ownPool" @update:modelValue="x => set('ownPool', x)">
        Spawn the mod's own car pool
      </BngSwitch>
      <BngSwitch :modelValue="!!v.autoTakeover" @update:modelValue="x => set('autoTakeover', x)">
        Borrow the game's traffic cars
      </BngSwitch>

      <BngCardHeading>Car pool</BngCardHeading>
      <table class="hw-table" v-if="pool.kinds && pool.kinds.length">
        <tr><th>Kind</th><th>In pool</th><th>Free</th></tr>
        <tr v-for="k in pool.kinds" :key="k.name">
          <td>{{ label(k.name) }}</td><td>{{ k.total }}</td><td>{{ k.free }}</td>
        </tr>
      </table>
      <p class="hw-warn" v-for="w in pool.missing || []" :key="w">{{ w }}</p>
      <BngButton label="Respawn pool" @click="set('respawnPool', true)" />

      <BngCardHeading>Swaps</BngCardHeading>
      <table class="hw-table">
        <tr><td>Total</td><td>{{ m.matched || 0 }}</td></tr>
        <tr><td>Same kind</td><td>{{ samePct }}</td></tr>
        <tr><td>Waited for a match</td><td>{{ m.noMatch || 0 }}</td></tr>
        <tr><td>Forced (car about to touch you)</td><td>{{ m.forcedMismatch || 0 }}</td></tr>
        <tr><td>Avg match cost</td><td>{{ (m.avgCost || 0).toFixed(2) }}</td></tr>
        <tr><td>Last trailer hitch</td><td>{{ m.couple || "-" }}</td></tr>
      </table>
      <p class="hw-warn" v-if="state.pauseTab">Pause tab: {{ state.pauseTab }}</p>
      <p class="hw-note">Logs: settings/hwTraffic/logs in the BeamNG user folder.</p>
    </div>
  </BngCard>
</template>

<script setup>
import { computed } from "vue"
import { BngButton, BngCard, BngCardHeading, BngSlider, BngSwitch } from "@/common/components/base"
import { useTraffic, KIND_LABEL } from "./useTraffic.js"

const { state, set } = useTraffic()
// the slider's change event may not carry the value: keep the last one it reported
const last = {}
const num = (x, k) => (typeof x === "number" ? x : last[k])
const v = computed(() => (state.value && state.value.values) || {})
const m = computed(() => (state.value && state.value.match) || {})
const pool = computed(() => (state.value && state.value.pool) || {})
const label = n => KIND_LABEL[n] || n
const samePct = computed(() => (m.value.matched ? Math.round((100 * m.value.sameBody) / m.value.matched) + "%" : "-"))
const strictLabel = computed(() => {
  const c = v.value.matchMaxCost || 4
  return c <= 1.5 ? "same look" : c <= 3.5 ? "same kind" : c <= 5 ? "similar size" : "loose"
})
</script>

<style scoped lang="scss">
.hw-card { width: 100%; }
.hw-body { padding: 1em; display: flex; flex-direction: column; gap: 0.5em; }
.hw-note { opacity: 0.7; font-size: 0.9em; margin-top: -0.25em; }
.hw-warn { color: #ffb84d; font-size: 0.9em; }
.hw-table td { padding: 0.15em 1em 0.15em 0; }
</style>
