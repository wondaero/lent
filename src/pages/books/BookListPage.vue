<script setup>
import { computed, onActivated, ref, watch } from 'vue'
import { normalizeRegNo, parseRegNo } from '@/lib/regNo'
import { useRouter } from 'vue-router'
import { books } from '@/api'
import { BOOK_STATUS, KDC, REGISTERING, bookStatusOf, bookStatusText } from '@/lib/constants'
import { addDays, fmtDate, num, callNumberLines, overdueDays } from '@/lib/format'
import { parseCallQuery, hasCallTokens, classPrefix, isAuthorMarkOk } from '@/lib/callNumber'
import { usePagedList } from '@/lib/usePagedList'
import SearchBox from '@/components/SearchBox.vue'
import Pagination from '@/components/Pagination.vue'
import KdcTag from '@/components/KdcTag.vue'
import ExportButton from '@/components/ExportButton.vue'
import { exportXlsx, fetchAll } from '@/lib/exportXlsx'

defineOptions({ name: 'BookListPage' })

const router = useRouter()
const { filters, page, rows, total, loading, perPage, load } = usePagedList(books.list, { keyword: '', status: '', category: '', sort: 'recent', from: '', to: '' })
// 등록번호로 통째로 검색하면 분실·폐기 책도 보이므로(API 규칙) 그때는 안내를 숨긴다
const showGoneTip = computed(() => !filters.status && parseRegNo(normalizeRegNo(filters.keyword)) == null)

// 등록일 기간(사용자 결정): 최근 1주·1달은 오늘부터 거꾸로(11-10이면 11-04~, 10-11~), 1년은 올해 1월 1일부터.
// 처음엔 전체: 도서 목록은 주로 서명·청구기호로 책을 찾는 화면이라 기간이 걸려 있으면 "책이 없다"고 착각하기 쉬움.
// 엑셀 내보내기도 같은 기간을 따른다(현재 검색·필터 결과 전체)
const periods = [['all', '전체'], ['week', '최근 1주'], ['month', '최근 1달'], ['year', '올해'], ['custom', '기간']]
const period = ref('all')
function presetRange(p) {
  const today = addDays(0)
  if (p === 'week') return { from: addDays(-6), to: today }
  if (p === 'month') {
    // 한 달 전 같은 날의 다음 날(11-10 → 10-11). 한 달 전에 그날이 없으면 그 달 말일 기준(03-31 → 02-28의 다음 날 = 03-01)
    const n = new Date()
    const d = new Date(n.getFullYear(), n.getMonth() - 1, Math.min(n.getDate(), new Date(n.getFullYear(), n.getMonth(), 0).getDate()) + 1)
    return { from: fmtDate(d), to: today }
  }
  if (p === 'year') return { from: `${new Date().getFullYear()}-01-01`, to: today }
  return { from: '', to: '' }
}
function setPeriod(p) {
  period.value = p
  if (p !== 'custom') Object.assign(filters, presetRange(p))
  else if (!filters.from) Object.assign(filters, presetRange('month'))
}

// 검색어 해석 결과를 보여줘서 "어떻게 찾고 있는지" 확인 가능하게
const parsed = computed(() => parseCallQuery(filters.keyword))
const chips = computed(() => {
  const q = parsed.value
  const out = []
  if (q.classNo) {
    const p = classPrefix(q.classNo)
    out.push({ label: '분류', value: q.classNo, hint: p.length < 3 && !p.includes('.') ? `${p.padEnd(3, 'x')} 전체` : '하위 포함' })
  }
  if (q.authorMark) out.push({ label: '저자기호', value: q.authorMark })
  if (q.volume) out.push({ label: '권차', value: `v.${q.volume}` })
  if (q.copy) out.push({ label: '복본', value: `c.${q.copy}` })
  if (q.rest && out.length) out.push({ label: '키워드', value: q.rest })
  return out
})

// 청구기호로 찾을 때는 서가 순서로 보는 게 자연스러움
watch(() => hasCallTokens(parsed.value), (isCall) => {
  if (isCall && filters.sort === 'recent') filters.sort = 'call'
})

async function exportList() {
  const all = await fetchAll(books.list, filters)
  // 기간을 걸었으면 파일 이름에 등록일 범위를 남긴다(예: 도서목록_등록일_2026-10-11~2026-11-10_내보낸날.xlsx)
  const range = filters.from || filters.to ? `_등록일_${filters.from || '처음'}~${filters.to || '오늘'}` : ''
  await exportXlsx(`도서목록${range}`, [
    { header: '등록번호', value: (b) => b.reg_no, width: 11 },
    { header: '청구기호', value: (b) => callNumberLines(b).join(' '), width: 18 },
    { header: '서명', value: (b) => b.title, width: 30 },
    { header: '총서명', value: (b) => b.series_title, width: 16 },
    { header: '저자', value: (b) => b.author, width: 14 },
    { header: '출판사', value: (b) => b.publisher, width: 12 },
    { header: '발행연도', value: (b) => b.pub_year, width: 8 },
    { header: 'ISBN', value: (b) => b.isbn, width: 15 },
    { header: '상태', value: (b) => bookStatusText(b), width: 12 },
    { header: '대출자', value: (b) => b.loan?.member_name, width: 8 },
    { header: '반납예정일', value: (b) => fmtDate(b.loan?.due_at) },
    { header: '등록일', value: (b) => fmtDate(b.created_at) },
  ], all)
}

// keep-alive: onActivated는 처음 열 때도 실행됨 → 여기서만 불러야 첫 진입에 두 번 조회하지 않음
// 캐시된 화면으로 돌아왔을 때 수정/삭제 결과 반영.
// 빠른 선택(최근 1주 등)은 돌아온 날 기준으로 다시 계산(날짜가 바뀌었으면 filters 변경 → 자동 재조회)
onActivated(() => {
  if (period.value === 'all' || period.value === 'custom') return load()
  const r = presetRange(period.value)
  if (r.from !== filters.from || r.to !== filters.to) Object.assign(filters, r)
  else load()
})
</script>

<template>
  <div>
    <div class="toolbar">
      <SearchBox v-model="filters.keyword" placeholder="청구기호(813.6 마83ㄷ), 서명, 저자, 등록번호" />
      <select v-model="filters.status" class="select w-auto" aria-label="상태">
        <option value="">전체 상태</option>
        <template v-for="(s, k) in BOOK_STATUS" :key="k">
          <option :value="k">{{ s.label }}</option>
          <option v-if="k === 'available'" value="registering">{{ REGISTERING.label }}</option>
        </template>
      </select>
      <select v-model="filters.category" class="select w-auto" aria-label="분류">
        <option value="">전체 분류</option>
        <option v-for="(k, i) in KDC" :key="i" :value="String(i)">{{ i }}00 {{ k }}</option>
      </select>
      <div class="grow" />
      <router-link to="/books/new" class="btn primary">+ 도서 등록</router-link>
    </div>
    <div class="toolbar">
      <span class="period-label">등록일</span>
      <div class="seg" role="group" aria-label="등록일 기간">
        <button v-for="p in periods" :key="p[0]" :class="{ on: period === p[0] }" @click="setPeriod(p[0])">{{ p[1] }}</button>
      </div>
      <template v-if="period === 'custom'">
        <input v-model="filters.from" type="date" class="input date" aria-label="시작일" />
        <span class="muted">~</span>
        <input v-model="filters.to" type="date" class="input date" aria-label="종료일" />
      </template>
      <span v-else-if="period !== 'all'" class="muted num range">{{ filters.from }} ~ {{ filters.to }}</span>
    </div>

    <div v-if="chips.length" class="parsed">
      <span class="muted">청구기호로 검색</span>
      <span v-for="c in chips" :key="c.label" class="chip">
        <b>{{ c.label }}</b> {{ c.value }}<small v-if="c.hint">· {{ c.hint }}</small>
      </span>
    </div>

    <div class="card">
      <div class="card-head">
        <span class="muted">총 <strong class="num" style="color: var(--text)">{{ num(total) }}</strong>권<small v-if="showGoneTip" class="gone-tip"> · 분실·폐기 도서 제외(상태에서 선택하면 보입니다)</small></span>
        <div class="head-right">
          <select v-model="filters.sort" class="select sort" aria-label="정렬">
            <option value="recent">최신 등록순</option>
            <option value="call">청구기호순 (서가순)</option>
            <option value="title">서명순</option>
          </select>
          <ExportButton :run="exportList" />
        </div>
      </div>
      <div v-if="loading" class="loading-bar" />
      <div class="tbl-wrap">
        <!-- 고정 레이아웃: 등록번호·청구기호·상태·등록일은 고정폭, 남는 폭은 서명·저자·출판사가 나눠 갖는다(서명이 가장 넓게) -->
        <table class="tbl fixed">
          <colgroup>
            <col class="w-regno" />
            <col class="w-call" />
            <col />
            <col class="w-author" />
            <col class="w-pub" />
            <col class="w-status" />
            <col class="w-date" />
          </colgroup>
          <thead>
            <tr><th>등록번호</th><th>청구기호</th><th>서명</th><th>저자</th><th>출판사</th><th>상태</th><th>등록일</th></tr>
          </thead>
          <tbody>
            <tr v-for="b in rows" :key="b.id" class="clickable" @click="router.push(`/books/${b.id}`)">
              <td class="num muted nowrap" :title="b.reg_no">{{ b.reg_no }}</td>
              <td class="call">
                <KdcTag :class-no="b.class_no" />
                <!-- 목록은 분류기호 + 저자기호만(사용자 결정). 권차·복본은 상세·라벨·엑셀에서 -->
                <!-- 저자기호가 형식에 안 맞으면(옛 시스템의 "글undefinedundefinedㅍ", "글ㅅ", 빈 값) 빨간 "저자기호 확인"(저장값은 그대로, 정리는 따로) -->
                <span v-if="!isAuthorMarkOk(b.author_mark)" class="mark mark-error" :title="b.author_mark ? `저장된 값: ${b.author_mark}` : '저자기호 없음'">저자기호 확인</span>
                <span v-else class="mark num">{{ b.author_mark }}</span>
              </td>
              <td class="title">{{ b.title }}<span v-if="b.series_title" class="sub">{{ b.series_title }}</span></td>
              <td class="ellipsis" :title="b.author">{{ b.author }}</td>
              <td class="ellipsis" :title="b.publisher">{{ b.publisher }}</td>
              <td class="ellipsis">
                <!-- 목록은 배지 + 반납 예정 월-일만(사용자 결정: 상태 칸을 좁게). 대출자·보류 사유는 마우스를 올리거나 상세에서 -->
                <span class="badge" :class="bookStatusOf(b)?.tone" :title="b.loan ? `${b.loan.member_name} · 반납 예정 ${fmtDate(b.loan.due_at)}` : b.hold_reason || (b.status === 'available' && !b.spine_label_printed ? '청구기호 라벨 미출력 · 출력하면 대출가능' : undefined)">{{ bookStatusOf(b)?.label }}</span>
                <span v-if="b.loan" class="sub num" :class="{ late: overdueDays(b.loan.due_at) }">~{{ fmtDate(b.loan.due_at).slice(5) }}</span>
              </td>
              <td class="num muted nowrap">{{ fmtDate(b.created_at) }}</td>
            </tr>
          </tbody>
        </table>
        <div v-if="!loading && !rows.length" class="empty">검색 결과가 없습니다.</div>
      </div>
      <Pagination v-model="page" :total="total" :per-page="perPage" />
    </div>
  </div>
</template>

<style scoped>
.head-right { display: flex; align-items: center; gap: 8px; }
.date { width: 150px; }
.period-label { font-size: 13px; font-weight: 600; color: var(--text-2); }
.range { font-size: 13px; }
.w-auto { width: auto; }
.sort { width: auto; height: 32px; font-size: 13.5px; }
.parsed { display: flex; flex-wrap: wrap; align-items: center; gap: 6px; margin: -4px 0 12px; font-size: 13px; }
.chip { display: inline-flex; align-items: center; gap: 4px; height: 26px; padding: 0 10px; border-radius: 13px; background: var(--brand-soft); color: var(--brand-ink); }
.chip b { font-weight: 600; }
.chip small { color: var(--text-3); }
/* 고정 열(등록번호·청구기호·상태·등록일) = 실제로 잰 글자 너비 + 칸 여백(16px) + 글꼴 차이 여유(약 8%, 도서관 PC는 맑은 고딕일 수 있음).
   나머지(서명·저자·출판사)가 남는 폭을 나눠 갖고 서명이 가장 넓다. 고정 열은 넘쳐도 옆 칸을 침범하지 않게 자른다 */
.fixed { table-layout: fixed; min-width: 980px; }
.fixed td { overflow: hidden; text-overflow: ellipsis; }
.w-regno { width: 114px; }   /* EM00011196 = 90px */
.w-call { width: 116px; }    /* 가장 긴 분류기호 태그 338.09231 = 91px (2026-11-08 실제 데이터) */
.w-status { width: 82px; }   /* 배지 "대출가능" = 58px */
.w-date { width: 106px; }    /* 2026-11-02 = 83px */
.w-author { width: 15%; }
.w-pub { width: 12%; }
.late { color: var(--red); font-weight: 600; }
.call .mark-error { color: var(--red); font-size: 12.5px; }
.ellipsis { overflow: hidden; text-overflow: ellipsis; white-space: nowrap; }
/* 청구기호: 분류기호(색 태그) 아래 줄에 저자기호(사용자 결정). 열 폭 = 가장 긴 분류기호 태그 */
.call { white-space: nowrap; }
.call .mark { display: block; margin-top: 3px; font-weight: 600; overflow: hidden; text-overflow: ellipsis; }
.title { font-weight: 500; overflow-wrap: anywhere; }
.gone-tip { font-size: 12px; }
</style>
