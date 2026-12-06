<!-- "Traffic" pause menu tab, first button: the settings most players need. Everything else is on Advanced and Debug.
     Labels are short on purpose (Aidan 2026-12-06: "only include settings that really matter, short and obvious"). -->
<template>
  <BngCard class="hw-card">
    <BngCardHeading type="ribbon">Traffic</BngCardHeading>
    <div class="hw-body" v-if="state">
      <BngSwitch :modelValue="state.enabled" @update:modelValue="v => set('enabled', v)">
        Highway traffic
      </BngSwitch>
      <p class="hw-note">Off gives the roads back to the game's own traffic.</p>

      <template v-if="state.enabled">
        <p class="hw-status">{{ statusLine }}</p>

        <BngCardHeading>Quality</BngCardHeading>
        <div class="hw-row">
          <BngButton v-for="p in state.presets" :key="p" :label="p"
            :accent="state.preset === p ? ACCENTS.primary : undefined" @click="set('preset', p)" />
        </div>
        <p class="hw-note">{{ presetNote }}</p>
        <BngSwitch :modelValue="!!v.autoEnabled" @update:modelValue="x => set('autoEnabled', x)">
          Draw less when FPS drops
        </BngSwitch>

        <BngCardHeading>Other roads</BngCardHeading>
        <BngSwitch :modelValue="!!v.worldTraffic" @update:modelValue="x => set('worldTraffic', x)">
          Game traffic on non-highway roads
        </BngSwitch>
        <p class="hw-warn" v-if="worldErr">{{ worldErr }}</p>
        <label>BeamNG.Earth distant lights</label>
        <div class="hw-row">
          <BngButton v-for="o in EARTH_LIGHTS" :key="o.value" :label="o.label"
            :accent="v.earthLights === o.value ? ACCENTS.primary : undefined" @click="set('earthLights', o.value)" />
        </div>
        <p class="hw-note">{{ earthLightsNote }}</p>
      </template>

      <template v-if="state.privacy">
        <BngCardHeading>Bugs and stats</BngCardHeading>
        <BngButton label="Report a bug (Ctrl + Alt + B)" @click="set('report', true)" />
        <template v-if="state.privacy.stats === null || state.privacy.stats === undefined">
          <p>Send anonymous stats?</p>
          <div class="hw-row">
            <BngButton label="Yes" @click="set('stats', true)" />
            <BngButton label="No" @click="set('stats', false)" />
          </div>
          <p class="hw-note">Regions you drive in and errors only. Helps pick where to add traffic data next.</p>
        </template>
        <template v-else>
          <BngSwitch :modelValue="!!state.privacy.stats" @update:modelValue="v => set('stats', v)">
            Send anonymous stats
          </BngSwitch>
          <p class="hw-note">Regions you drive in and errors only. No names, positions or routes.</p>
        </template>
        <template v-if="!state.privacy.helper.connected && !state.privacy.never">
          <p>Reports and stats need the Traffic helper.</p>
          <p class="hw-note">{{ state.privacy.notice }}</p>
          <p v-if="state.privacy.install">{{ state.privacy.install.text }}</p>
          <div class="hw-row" v-if="state.privacy.canInstall && !(state.privacy.install && state.privacy.install.step !== 'failed')">
            <BngButton label="Install helper" @click="set('installHelper', true)" />
            <BngButton label="Don't ask again" @click="set('helperNever', true)" />
          </div>
          <p v-if="!state.privacy.canInstall" class="hw-note">{{ state.privacy.manual }}</p>
        </template>
      </template>

      <p class="hw-note">Version {{ state.version }}. More settings: Advanced.</p>
    </div>
    <div class="hw-body" v-else-if="loaded">
      <p>The traffic mod is not loaded.</p>
    </div>
  </BngCard>
</template>

<script setup>
import { computed } from "vue"
import { ACCENTS, BngButton, BngCard, BngCardHeading, BngSwitch } from "@/common/components/base"
import { useTraffic } from "./useTraffic.js"

const { state, loaded, set } = useTraffic()
const v = computed(() => (state.value && state.value.values) || {})

const PRESET_NOTE = {
  Low: "Laptops and Steam Deck.",
  Medium: "Most PCs. The default.",
  High: "Fast PCs: more cars, drawn further.",
  Ultra: "Top PCs: 10 physics cars, most traffic.",
  Custom: "Custom: changed on the Advanced page. Pick a preset to go back.",
}
const presetNote = computed(() => PRESET_NOTE[state.value && state.value.preset] || "")

const statusLine = computed(() => {
  const s = state.value
  if (!s) return ""
  if (!s.onCorridor) return s.status || "Waiting for a highway."
  const c = s.cars || {}
  return `${s.corridor || "On a highway"}: ${(c.real || 0) + (c.near || 0) + (c.puppets || 0)} cars near you.`
})

const EARTH_LIGHTS = [
  { value: "leave", label: "Earth decides" },
  { value: "ours", label: "Off on highways" },
  { value: "all", label: "Off" },
]
const earthLightsNote = computed(() => {
  const s = state.value
  const val = v.value.earthLights
  if (val === "ours" && s && s.earthLights && s.earthLights.state === "missing") return "This BeamNG.Earth version has none to turn off."
  if (val === "ours") return "No double lights on highways."
  if (val === "all") return "Earth's distant lights are off everywhere."
  return "If you see two sets of lights on highways, pick Off on highways."
})

const worldErr = computed(() => {
  const w = state.value && state.value.world
  if (!w || !v.value.worldTraffic || w.state !== "failed") return ""
  return `Game traffic could not start${w.err ? `: ${w.err}` : ""}.`
})
</script>

<style scoped lang="scss">
.hw-card { width: 100%; }
.hw-body { padding: 1em; display: flex; flex-direction: column; gap: 0.5em; }
.hw-status { font-weight: 600; }
.hw-note { opacity: 0.7; font-size: 0.9em; margin-top: -0.25em; }
.hw-warn { color: #ffb84d; font-size: 0.9em; }
.hw-row { display: flex; flex-wrap: wrap; gap: 0.5em; }   /* #69: wrap, never cut off the third button */
</style>
