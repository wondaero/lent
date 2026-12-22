<script setup>
// 청구기호 라벨(책등). 도서를 등록하면 "미출력"으로 쌓이고, 라벨지 한 장 분량이 모이면 한 번에 출력한다
import { computed, nextTick, onMounted, ref, shallowRef, watch } from 'vue'
import { onBeforeRouteLeave } from 'vue-router'
import { books } from '@/api'
import { callNumberLines } from '@/lib/format'
import { useLabelSheet, USED, FREE } from '@/lib/useLabelSheet'
import { toast } from '@/stores/toast'
import LabelSheetFields from './LabelSheetFields.vue'
import PrintCheckDialog from './PrintCheckDialog.vue'
import PrintTip from './PrintTip.vue'

const { s, v, reset, perPage, skip, paginate, startAt, sheetStyle } = useLabelSheet('lent.labelSettings', {
  type: 'call',       // call: 청구기호 전체 | class: 분류기호 | author: 저자기호
  showRegNo: false,   // 분류기호·저자기호만 뽑을 때만 해당. 청구기호 라벨은 등록번호가 항상 들어간다
  // 실제 라벨지(2026-11-14 사용자 확인): 라벨 30×31mm, 사이 가로 8mm·세로 11mm, 위 여백 28mm
  //   → 5칸 × 6줄 = 30칸. 왼쪽 여백 = (210 − 30×5 − 8×4) ÷ 2 = 14mm, 아래 여백도 28mm(대칭)
  cols: 5,
  width: 30,          // mm
  height: 31,
  gapX: 8,
  gapY: 11,
  top: 28,
  left: 14,
  fontSize: 12,       // pt
})

const candidates = shallowRef([])
const selected = ref(new Set())
const loading = ref(false)
const addCode = ref('')

onMounted(loadUnprinted)

// 미출력 도서 전부(최근 등록순). 서버가 한 번에 최대 1000건만 주므로 나눠 받는다
//   (예전엔 1000건만 받아 그보다 많으면 나머지가 말없이 빠졌다)
const FETCH = 1000
async function loadUnprinted() {
  loading.value = true
  try {
    const all = []
    for (let page = 1; ; page++) {
      const res = await books.list({ label: 'unprinted', perPage: FETCH, page })
      all.push(...res.rows)
      if (res.rows.length < FETCH || all.length >= res.total) break
    }
    candidates.value = all
    touched.value = false
    selected.value = new Set(firstSheetIds())
  } catch (e) { toast.error(e) }
  finally { loading.value = false }
}

// 라벨지 한 장씩 묶음. 첫 묶음은 시작 칸 이후 남은 칸 수만큼(쓰다 남은 라벨지에 딱 맞게)
const firstCap = computed(() => perPage.value - skip.value)
const groups = computed(() => {
  const out = []
  const list = candidates.value
  for (let i = 0, no = 1; i < list.length; no++) {
    const size = no === 1 ? firstCap.value : perPage.value
    out.push({ no, from: i + 1, items: list.slice(i, i + size) })
    i += size
  }
  return out
})
const firstSheetIds = () => (groups.value[0]?.items ?? []).map((b) => b.id)

// 처음엔 첫 장 분량만 선택(사용자 결정 2026-12-12): 미출력이 많을 때 전부 선택돼 있으면
// [잘 나왔어요] 한 번에 수백 권이 출력 완료가 될 수 있었다. 직원이 고르기 전에는 시작 칸을 바꾸면 따라 바뀐다
const touched = ref(false)
watch(firstCap, () => { if (!touched.value) selected.value = new Set(firstSheetIds()) })

async function addByCode() {
  const code = addCode.value.trim()
  addCode.value = ''
  if (!code) return
  try {
    const b = await books.getByRegNo(code)
    if (!candidates.value.some((x) => x.id === b.id)) candidates.value = [b, ...candidates.value]
    touched.value = true
    selected.value = new Set(selected.value).add(b.id)
  } catch (e) { toast.error(e) }
}

function setSelected(next) {
  touched.value = true
  selected.value = next
}
function toggle(id) {
  const next = new Set(selected.value)
  next.has(id) ? next.delete(id) : next.add(id)
  setSelected(next)
}
const allChecked = computed(() => candidates.value.length > 0 && selected.value.size === candidates.value.length)
function toggleAll() {
  setSelected(allChecked.value ? new Set() : new Set(candidates.value.map((b) => b.id)))
}
const groupState = (g) => {
  const n = g.items.filter((b) => selected.value.has(b.id)).length
  return n === 0 ? 'none' : n === g.items.length ? 'all' : 'some'
}
function toggleGroup(g) {
  const next = new Set(selected.value)
  const on = groupState(g) !== 'all'
  for (const b of g.items) on ? next.add(b.id) : next.delete(b.id)
  setSelected(next)
}

function linesOf(b) {
  if (s.type === 'class') return [b.class_no]
  if (s.type === 'author') return [b.author_mark]
  return callNumberLines(b)
}

const selectedBooks = computed(() => candidates.value.filter((b) => selected.value.has(b.id)))
// 인쇄 중(출력 확인 전)에는 출력한 목록을 고정
const printing = ref(null)    // { books }
const labels = computed(() => printing.value?.books ?? selectedBooks.value)
const pages = computed(() => paginate(labels.value))
// 모아서 출력하기: 마지막 장에 남는 칸 수(라벨지 낭비 판단용)
const emptyCells = computed(() => {
  const used = (skip.value + labels.value.length) % perPage.value
  return used ? perPage.value - used : 0
})

// 장마다 위쪽 여백에 "3 / 30 · 첫 라벨 …"을 찍는다(사용자 결정 2026-12-12): 여러 장을 뽑았을 때
// 출력물만 보고 몇 번째 장인지 알아야 확인 창에서 안 나온 장을 뺄 수 있다. 위 여백이 좁으면 라벨에 겹치므로 생략
const HEAD_MIN_TOP = 10   // mm
const showHead = computed(() => v.value.top >= HEAD_MIN_TOP)
const firstOf = (cells) => cells.find(Boolean)
const shortTitle = (t = '') => (t.length > 18 ? `${t.slice(0, 18)}…` : t)
const headOf = (cells, pi) => {
  const b = firstOf(cells)
  return `${pi + 1} / ${pages.value.length}` + (b ? ` · 첫 라벨 ${b.reg_no} ${shortTitle(b.title)}` : '')
}

// 출력 완료 표시는 출력물을 확인한 뒤에만(안 나온 책이 목록에서 빠지면 라벨 없이 서가에 꽂힘).
// 여러 장이면 장마다 확인: 중간에 용지가 걸려 일부 장만 안 나왔을 때 그 장의 책만 미출력에 남긴다
const okSheets = ref(new Set())
const printedSheets = computed(() => (printing.value ? pages.value.map((cells) => cells.filter(Boolean)) : []))
async function print() {
  if (!labels.value.length) return toast('출력할 도서를 선택해주세요.', 'error')
  printing.value = { books: [...labels.value] }
  await nextTick()
  okSheets.value = new Set(pages.value.map((_, i) => i))
  window.print()
}
const printWin = () => window.print()
function toggleSheet(i) {
  const next = new Set(okSheets.value)
  next.has(i) ? next.delete(i) : next.add(i)
  okSheets.value = next
}
const okBooks = computed(() => printedSheets.value.filter((_, i) => okSheets.value.has(i)).flat())
async function printOk() {
  try {
    const ok = okBooks.value
    const left = printing.value.books.length - ok.length
    await books.markLabelPrinted(ok.map((b) => b.id))
    printing.value = null
    // 출력이 끝나면 시작 칸은 1번째로(사용자 결정 2026-12-12): 쓰다 남은 라벨지를 채웠으면 다음은 새 라벨지인데,
    // 시작 칸이 남아 있으면 새 라벨지의 앞 칸이 버려졌다
    s.skip = 0
    toast(left ? `${ok.length}권을 출력 완료로 표시했습니다. 안 나온 ${left}권은 미출력 목록에 남습니다.` : '출력 완료로 표시했습니다.')
    loadUnprinted()
  } catch (e) { toast.error(e) }
}
function printCancel() {
  printing.value = null
  toast('출력 완료로 표시하지 않았습니다. 미출력 목록에 그대로 남습니다.')
}
onBeforeRouteLeave(() => {
  if (!printing.value) return true
  toast('출력물 확인을 먼저 해주세요.', 'error')
  return false
})
</script>

<template>
  <div class="print-page">
    <div class="controls no-print">
      <slot />
      <section class="card">
        <div class="card-head"><h3>출력 대상 <span class="muted num">{{ labels.length }} / 미출력 {{ candidates.length }}권</span></h3></div>
        <div class="card-body stack">
          <p class="sheet-note">
            A4 한 장 <b class="num">{{ perPage }}</b>칸 ·
            <template v-if="emptyCells">마지막 장 <b class="num">{{ emptyCells }}</b>칸 남음</template>
            <template v-else-if="labels.length">빈칸 없이 꽉 참</template>
            <template v-else>등록한 도서가 여기에 쌓입니다</template>
          </p>
          <form class="inline" @submit.prevent="addByCode">
            <input v-model="addCode" class="input num" placeholder="등록번호 스캔으로 추가(재출력)" />
            <button class="btn" type="submit">추가</button>
          </form>
          <div class="pick-head">
            <label><input type="checkbox" :checked="allChecked" @change="toggleAll" /> 전체 선택</label>
            <button class="btn ghost sm" @click="loadUnprinted">미출력 목록 새로고침</button>
          </div>
          <div v-if="loading" class="loading-bar" />
          <ul class="pick">
            <template v-for="g in groups" :key="g.no">
              <li class="group">
                <label>
                  <input type="checkbox" :checked="groupState(g) === 'all'" :indeterminate="groupState(g) === 'some'" @change="toggleGroup(g)" />
                  <span class="grow"><b>{{ g.no }}장</b> <span class="muted num small">{{ g.from }}~{{ g.from + g.items.length - 1 }} · {{ g.items.length }}권</span></span>
                </label>
              </li>
              <li v-for="b in g.items" :key="b.id">
                <label>
                  <input type="checkbox" :checked="selected.has(b.id)" @change="toggle(b.id)" />
                  <span class="grow"><span class="t">{{ b.title }}</span><span class="muted num small">{{ b.reg_no }} · {{ callNumberLines(b).join(' ') }}</span></span>
                </label>
              </li>
            </template>
            <li v-if="!loading && !candidates.length" class="empty small">라벨 미출력 도서가 없습니다.</li>
          </ul>
        </div>
      </section>

      <section class="card">
        <div class="card-head"><h3>라벨 설정</h3><button class="btn ghost sm" @click="reset">기본값</button></div>
        <div class="card-body stack">
          <div class="seg">
            <button :class="{ on: s.type === 'call' }" @click="s.type = 'call'">청구기호</button>
            <button :class="{ on: s.type === 'class' }" @click="s.type = 'class'">분류기호</button>
            <button :class="{ on: s.type === 'author' }" @click="s.type = 'author'">저자기호</button>
          </div>
          <LabelSheetFields :s="s" />
          <label v-if="s.type !== 'call'" class="check"><input v-model="s.showRegNo" type="checkbox" /> 등록번호 함께 표시</label>
          <PrintTip />
          <button class="btn primary lg" :disabled="!labels.length" @click="print">인쇄 ({{ labels.length }}개 · A4 {{ pages.length }}장)</button>
        </div>
      </section>
    </div>

    <PrintCheckDialog
      :open="!!printing" :ok-label="printedSheets.length > 1 ? `잘 나왔어요 (${okSheets.size}장)` : '잘 나왔어요'"
      :ok-disabled="printedSheets.length > 1 && !okSheets.size"
      @ok="printOk" @retry="printWin" @cancel="printCancel"
    >
      <p v-if="printing">청구기호 라벨 <b class="num">{{ printing.books.length }}</b>개 · A4 <b class="num">{{ printedSheets.length }}</b>장</p>
      <p>라벨이 칸에 맞게, 글자가 잘리지 않고 나왔나요?</p>
      <template v-if="printedSheets.length > 1">
        <p class="sheet-check-note">안 나온 장은 체크를 빼세요. 몇 번째 장인지는 출력물 위쪽 여백의 <b>"3 / {{ printedSheets.length }} · 첫 라벨 …"</b>을 보세요.</p>
        <ul class="sheet-check">
          <li v-for="(bs, i) in printedSheets" :key="i">
            <label>
              <input type="checkbox" :checked="okSheets.has(i)" @change="toggleSheet(i)" />
              <span><b class="num">{{ i + 1 }}장</b> <span class="muted">· 첫 라벨 <span class="num">{{ bs[0]?.reg_no }}</span> {{ shortTitle(bs[0]?.title) }} · {{ bs.length }}개</span></span>
            </label>
          </li>
        </ul>
      </template>
    </PrintCheckDialog>

    <div class="preview">
      <div v-for="(cells, pi) in pages" :key="pi" class="sheet" :style="sheetStyle">
        <div v-if="showHead && firstOf(cells)" class="sheet-head" :style="{ top: `${v.top / 2}mm`, left: `${v.left}mm` }">{{ headOf(cells, pi) }}</div>
        <div
          v-for="(b, ci) in cells" :key="ci" class="label"
          :class="{ used: b === USED, free: b === FREE, pick: pi === 0 && !printing, start: pi === 0 && ci === skip }"
          :title="pi === 0 && !printing ? '이 칸부터 인쇄' : undefined"
          @click="!printing && startAt(pi, ci)"
        >
          <!-- 청구기호 라벨 형식(사용자 결정 2026-11-14): 가운데 정렬, 분류기호·저자기호(·권차 복본)는 라벨 위쪽에,
               등록번호는 라벨 아래쪽에 붙이되 가장자리와 조금 띄운다(.call-label) -->
          <div v-if="b && s.type === 'call'" class="call-label">
            <div>
              <div v-for="(line, li) in linesOf(b)" :key="li" class="line">{{ line }}</div>
            </div>
            <div class="reg">{{ b.reg_no }}</div>
          </div>
          <template v-else-if="b">
            <div v-for="(line, li) in linesOf(b)" :key="li" class="line">{{ line }}</div>
            <div v-if="s.showRegNo" class="reg">{{ b.reg_no }}</div>
          </template>
        </div>
      </div>
    </div>
  </div>
</template>

<style scoped>
.pick .group { position: sticky; top: 0; z-index: 1; background: var(--surface-2); }
.pick .group label { padding: 6px 10px; font-size: 13px; }
.sheet-head { position: absolute; transform: translateY(-50%); font: 400 8pt 'Malgun Gothic', sans-serif; color: #555; white-space: nowrap; }
.sheet-check-note { font-size: 13px; }
.sheet-check { list-style: none; margin: 0; padding: 0; max-height: 220px; overflow: auto; border: 1px solid var(--line); border-radius: 8px; }
.sheet-check li + li { border-top: 1px solid var(--line); }
.sheet-check label { display: flex; gap: 8px; align-items: center; padding: 6px 10px; font-size: 13px; cursor: pointer; }
</style>
