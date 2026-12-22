<script setup>
// 인쇄 후 출력물 확인 창. 브라우저는 실제로 출력됐는지 알 수 없어서 사람이 출력물을 보고 답해야 한다.
// 세 버튼 중 하나를 누르기 전에는 닫히지 않는다(바깥 클릭·Esc 무시, 화면 이동은 각 탭에서 막음)
import { nextTick, onBeforeUnmount, ref, watch } from 'vue'

const props = defineProps({
  open: { type: Boolean, default: false },
  cancelLabel: { type: String, default: '인쇄 안 함' },
  okLabel: { type: String, default: '잘 나왔어요' },
  okDisabled: { type: Boolean, default: false },   // 여러 장 중 잘 나온 장을 하나도 고르지 않았을 때
})
const emit = defineEmits(['ok', 'retry', 'cancel'])

// 창이 열려 있는 동안 뒤 화면(#app)을 inert로: Tab으로 뒤쪽 탭 버튼·메뉴에 가서 눌러 창을 우회하던 문제 방지
// (이 창은 body로 옮겨져 #app 밖에 있으므로 영향 없음)
const okBtn = ref(null)
const setInert = (on) => document.getElementById('app')?.toggleAttribute('inert', on)
watch(() => props.open, (on) => {
  setInert(on)
  if (on) nextTick(() => okBtn.value?.focus())
}, { immediate: true })
onBeforeUnmount(() => setInert(false))
</script>

<template>
  <Teleport to="body">
    <div v-if="open" class="modal-scrim no-print">
      <div class="modal card" role="alertdialog" aria-modal="true" aria-labelledby="print-check-title">
        <div class="card-head"><h3 id="print-check-title">출력물을 확인해주세요</h3></div>
        <div class="body">
          <slot />
          <p class="muted hint">인쇄를 취소했거나 아직 안 나왔다면 [다시 인쇄], 잘못 나왔으면 라벨지를 바꾸고 [다시 인쇄]를 누르세요.</p>
          <!-- 위치가 밀렸을 때 라벨 설정 숫자부터 고치는 실수를 막으려고 -->
          <p class="muted hint">위치가 통째로 밀렸다면 라벨 설정을 고치기 전에, 인쇄 창의 <b>여백: 없음</b> · <b>배율: 100%</b>부터 확인하세요.</p>
        </div>
        <div class="foot">
          <button type="button" class="btn" @click="emit('cancel')">{{ cancelLabel }}</button>
          <div class="grow" />
          <button type="button" class="btn secondary" @click="emit('retry')">다시 인쇄</button>
          <button ref="okBtn" type="button" class="btn primary" :disabled="okDisabled" @click="emit('ok')">{{ okLabel }}</button>
        </div>
      </div>
    </div>
  </Teleport>
</template>

<style scoped>
.modal-scrim { position: fixed; inset: 0; z-index: 60; background: rgb(0 0 0 / .4); display: grid; place-items: center; padding: 16px; }
.modal { width: min(480px, 100%); box-shadow: var(--shadow); }
.body { padding: 16px 18px 4px; display: grid; gap: 10px; font-size: 14.5px; }
.body :deep(p) { margin: 0; }
.hint { font-size: 13px; }
.foot { display: flex; flex-wrap: wrap; align-items: center; gap: 8px; padding: 14px 18px 16px; }
.grow { flex: 1; }
</style>
