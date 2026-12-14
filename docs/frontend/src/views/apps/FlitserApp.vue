<script setup lang="ts">
// TS Tablet: Flitser-app. Abonnement + lijst met flitsers (data uit source/client/flitser.lua).
import { Gauge, Lock, Navigation, RefreshCw } from 'lucide-vue-next'
import { computed, onMounted, ref } from 'vue'

import { usePhoneStore } from '@/stores/phone'
import {
  SkyAppPage,
  SkyButton,
  SkyDialog,
  SkyDialogButton,
  SkyEmptyState,
  SkyGlass,
  SkyNavbar,
  SkyNotification,
  SkyScrollArea,
  SkySpinner,
  SkyToggle,
} from '@/ui'
import { nuiCall } from '@/utils/nui'

type FlitserCamera = {
  distance: number
  id: string
  name: string
  speedLimit: number
  street: string
  x: number
  y: number
  z: number
}

type FlitserState = {
  account: 'bank' | 'cash'
  active: boolean
  allowAutoRenew: boolean
  autoRenew: boolean
  cameras: FlitserCamera[]
  days: number
  paidUntil: number | null
  price: number
  via: 'tablet' | 'sky' | null
}

const phone = usePhoneStore()
const state = ref<FlitserState | null>(null)
const loading = ref(false)
const busy = ref(false)
const error = ref('')
const confirmOpened = ref(false)
const confirmAutoRenew = ref(false)
const toastOpened = ref(false)
const toastText = ref('')
let toastTimer: ReturnType<typeof setTimeout> | undefined

const t = (key: string, replacements: Record<string, string> = {}) =>
  phone.t(`Apps.flitser.${key}`, replacements)

function translatedError(code: string): string {
  const key = `Apps.flitser.errors.${code}`
  const translated = phone.t(key)
  return translated === key ? t('unavailable') : translated
}

function showToast(text: string): void {
  toastText.value = text
  toastOpened.value = true
  if (toastTimer) clearTimeout(toastTimer)
  toastTimer = setTimeout(() => (toastOpened.value = false), 2800)
}

function formatPrice(value: number): string {
  return new Intl.NumberFormat(phone.lang, {
    currency: 'USD',
    maximumFractionDigits: 0,
    style: 'currency',
  }).format(value)
}

function formatDate(seconds: number): string {
  return new Intl.DateTimeFormat(phone.lang, {
    dateStyle: 'medium',
    timeStyle: 'short',
  }).format(seconds * 1000)
}

function formatDistance(meters: number): string {
  return meters >= 1000
    ? t('distanceKm', { distance: (meters / 1000).toFixed(1) })
    : t('distance', { distance: String(meters) })
}

const priceText = computed(() =>
  state.value
    ? t('price', {
        days: String(state.value.days),
        price: formatPrice(state.value.price),
      })
    : '',
)

const statusText = computed(() => {
  const current = state.value
  if (!current) return ''
  if (current.active && current.paidUntil)
    return t('activeUntil', { date: formatDate(current.paidUntil) })
  if (current.paidUntil)
    return t('expiredOn', { date: formatDate(current.paidUntil) })
  return t('pitch')
})

async function request(
  endpoint: string,
  data: Record<string, unknown> = {},
): Promise<boolean> {
  const response = await nuiCall<FlitserState>(`flitser:${endpoint}`, data)
  if (response.success && response.data) {
    state.value = response.data
    error.value = ''
    return true
  }
  error.value = response.error ?? 'request_failed'
  return false
}

async function load(): Promise<void> {
  loading.value = true
  await request('state')
  loading.value = false
}

function openConfirm(): void {
  confirmAutoRenew.value = state.value?.autoRenew ?? false
  confirmOpened.value = true
}

async function subscribe(): Promise<void> {
  if (busy.value) return
  busy.value = true
  const ok = await request('subscribe', { autoRenew: confirmAutoRenew.value })
  busy.value = false
  confirmOpened.value = false
  showToast(ok ? t('subscribed') : translatedError(error.value))
}

async function toggleAutoRenew(): Promise<void> {
  if (busy.value || !state.value) return
  busy.value = true
  const ok = await request('auto-renew', { enabled: !state.value.autoRenew })
  busy.value = false
  if (!ok) showToast(translatedError(error.value))
}

async function setRoute(camera: FlitserCamera): Promise<void> {
  const response = await nuiCall('flitser:waypoint', {
    x: camera.x,
    y: camera.y,
  })
  showToast(response.success ? t('routeSet') : t('unavailable'))
}

onMounted(load)
</script>

<template>
  <SkyAppPage
    class="flitser-page"
    :label="t('name')"
    :dark="phone.isDarkMode"
    accent="#f5b300"
    accent-soft="rgba(245, 179, 0, 0.16)"
  >
    <SkyNavbar variant="large" :subtitle="t('subtitle')" :title="t('name')" />

    <div v-if="loading && !state" class="flitser-state">
      <SkySpinner />
      <span>{{ phone.t('Common.loading') }}</span>
    </div>

    <SkyEmptyState
      v-else-if="!state"
      class="flitser-state"
      tone="danger"
      :title="t('unavailable')"
      :body="translatedError(error)"
    >
      <template #icon><Gauge :size="31" /></template>
      <template #actions>
        <SkyButton rounded @click="load">{{ t('tryAgain') }}</SkyButton>
      </template>
    </SkyEmptyState>

    <SkyScrollArea v-else padded class="flitser-scroll">
      <SkyGlass class="flitser-subscription">
        <div class="flitser-subscription__heading">
          <span>
            <small>{{ t('subscriptionTitle') }}</small>
            <strong :class="{ 'is-active': state.active }">
              {{ state.active ? t('active') : t('inactive') }}
            </strong>
          </span>
          <i><Gauge :size="26" /></i>
        </div>
        <p>{{ statusText }}</p>
        <p v-if="state.via === 'sky'" class="flitser-muted">
          {{ t('viaSky') }}
        </p>
        <div class="flitser-subscription__price">
          <b>{{ priceText }}</b>
          <small>{{
            t('account', { account: t(`accounts.${state.account}`) })
          }}</small>
        </div>
        <label
          v-if="state.allowAutoRenew && state.via !== 'sky' && state.paidUntil"
          class="flitser-toggle"
        >
          <span>
            <strong>{{ t('autoRenew') }}</strong>
            <small>{{ t('autoRenewBody') }}</small>
          </span>
          <SkyToggle
            :checked="state.autoRenew"
            :disabled="busy"
            :aria-label="t('autoRenew')"
            @change="toggleAutoRenew"
          />
        </label>
        <SkyButton rounded :disabled="busy" @click="openConfirm">
          {{ state.active ? t('extend') : t('subscribe') }}
        </SkyButton>
      </SkyGlass>

      <div class="flitser-section-title">
        <span>{{ t('camerasTitle') }}</span>
        <button
          v-if="state.active"
          type="button"
          class="flitser-refresh"
          :aria-label="phone.t('Common.refresh')"
          :disabled="loading"
          @click="load"
        >
          <RefreshCw :size="16" />
        </button>
      </div>

      <SkyGlass v-if="!state.active" class="flitser-locked">
        <Lock :size="22" />
        <span>{{ t('locked') }}</span>
      </SkyGlass>

      <SkyGlass v-else-if="!state.cameras.length" class="flitser-locked">
        <Gauge :size="22" />
        <span>{{ t('noCameras') }}</span>
      </SkyGlass>

      <ul v-else class="flitser-list">
        <li v-for="camera in state.cameras" :key="camera.id">
          <SkyGlass class="flitser-camera">
            <span class="flitser-camera__limit">{{ camera.speedLimit }}</span>
            <span class="flitser-camera__body">
              <strong>{{ camera.name || t('unnamed') }}</strong>
              <small>
                {{ camera.street ? `${camera.street} · ` : ''
                }}{{ formatDistance(camera.distance) }}
              </small>
            </span>
            <SkyButton small rounded clear @click="setRoute(camera)">
              <Navigation :size="15" />
              {{ t('route') }}
            </SkyButton>
          </SkyGlass>
        </li>
      </ul>
    </SkyScrollArea>

    <SkyDialog
      :opened="confirmOpened"
      @backdropclick="confirmOpened = false"
      @escape="confirmOpened = false"
    >
      <template #title>{{ t('confirmTitle') }}</template>
      <div v-if="state" class="flitser-dialog">
        <p>
          {{
            t('confirmBody', {
              days: String(state.days),
              price: formatPrice(state.price),
            })
          }}
        </p>
        <label v-if="state.allowAutoRenew" class="flitser-toggle">
          <span>
            <strong>{{ t('autoRenew') }}</strong>
          </span>
          <SkyToggle
            :checked="confirmAutoRenew"
            :aria-label="t('autoRenew')"
            @change="confirmAutoRenew = !confirmAutoRenew"
          />
        </label>
      </div>
      <template #buttons>
        <SkyDialogButton @click="confirmOpened = false">
          {{ phone.t('Common.cancel') }}
        </SkyDialogButton>
        <SkyDialogButton strong :disabled="busy" @click="subscribe">
          {{ busy ? t('subscribing') : t('subscribe') }}
        </SkyDialogButton>
      </template>
    </SkyDialog>

    <SkyNotification
      :opened="toastOpened"
      :text="toastText"
      @click="toastOpened = false"
    />
  </SkyAppPage>
</template>

<style scoped>
.flitser-state {
  align-items: center;
  display: flex;
  flex: 1;
  flex-direction: column;
  gap: 12px;
  justify-content: center;
}

.flitser-scroll {
  display: flex;
  flex-direction: column;
  gap: 14px;
}

.flitser-subscription {
  display: flex;
  flex-direction: column;
  gap: 10px;
  padding: 18px;
}

.flitser-subscription p {
  margin: 0;
  opacity: 0.85;
}

.flitser-subscription__heading {
  align-items: center;
  display: flex;
  justify-content: space-between;
}

.flitser-subscription__heading span {
  display: flex;
  flex-direction: column;
}

.flitser-subscription__heading small,
.flitser-muted,
.flitser-subscription__price small,
.flitser-toggle small {
  font-size: 12px;
  opacity: 0.65;
}

.flitser-subscription__heading strong {
  font-size: 22px;
}

.flitser-subscription__heading strong.is-active {
  color: #37d67a;
}

.flitser-subscription__heading i {
  align-items: center;
  background: rgba(245, 179, 0, 0.16);
  border-radius: 14px;
  color: #f5b300;
  display: flex;
  height: 46px;
  justify-content: center;
  width: 46px;
}

.flitser-subscription__price {
  display: flex;
  flex-direction: column;
}

.flitser-toggle {
  align-items: center;
  display: flex;
  gap: 12px;
  justify-content: space-between;
}

.flitser-toggle span {
  display: flex;
  flex-direction: column;
}

.flitser-section-title {
  align-items: center;
  display: flex;
  font-size: 13px;
  font-weight: 600;
  justify-content: space-between;
  opacity: 0.75;
  padding: 0 4px;
  text-transform: uppercase;
}

.flitser-refresh {
  background: none;
  border: 0;
  color: inherit;
  cursor: pointer;
  display: flex;
  padding: 4px;
}

.flitser-locked {
  align-items: center;
  display: flex;
  gap: 12px;
  padding: 16px;
}

.flitser-list {
  display: flex;
  flex-direction: column;
  gap: 10px;
  list-style: none;
  margin: 0;
  padding: 0;
}

.flitser-camera {
  align-items: center;
  display: flex;
  gap: 12px;
  padding: 12px 14px;
}

.flitser-camera__limit {
  align-items: center;
  background: #fff;
  border: 4px solid #d7261e;
  border-radius: 50%;
  color: #111;
  display: flex;
  flex-shrink: 0;
  font-size: 15px;
  font-weight: 800;
  height: 44px;
  justify-content: center;
  width: 44px;
}

.flitser-camera__body {
  display: flex;
  flex: 1;
  flex-direction: column;
  min-width: 0;
}

.flitser-camera__body strong,
.flitser-camera__body small {
  overflow: hidden;
  text-overflow: ellipsis;
  white-space: nowrap;
}

.flitser-camera__body small {
  font-size: 12px;
  opacity: 0.65;
}

.flitser-dialog {
  display: flex;
  flex-direction: column;
  gap: 12px;
}

.flitser-dialog p {
  margin: 0;
}
</style>
