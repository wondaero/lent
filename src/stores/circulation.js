import { reactive } from 'vue'

// 대출 화면 ↔ 반납 화면이 주고받는 것(두 화면은 같은 컴포넌트를 모드만 바꿔 각각 캐시한다)
//   pending:   화면마다 아직 처리하지 않은 권수 → 메뉴 옆 숫자(다른 화면으로 넘어가도 모아 둔 책을 잊지 않게)
//   handoff:   "반납할 책입니다. 반납으로 이동할까요?"에서 [이동]을 누른 책 → 넘어간 화면이 받아 처리 목록에 넣는다
//   returners: 반납 화면에서 방금 반납 처리한 책의 대출자 → 대출 화면의 "반납한 분이 빌리시나요?" 배지(자동 선택 X)
export const circulation = reactive({
  pending: { loan: 0, return: 0 },
  handoff: { loan: [], return: [] },
  returners: [],
  returnersAt: 0,
})

// 오래된 반납자 배지가 다음 사람 대출 때 남아 있지 않게 10분 지나면 버린다
const RETURNERS_TTL = 10 * 60 * 1000

export function setReturners(list) {
  circulation.returners = list
  circulation.returnersAt = Date.now()
}

// 대출 화면을 열 때마다 확인(배지는 circulation.returners를 그대로 읽는다)
export function dropStaleReturners() {
  if (circulation.returners.length && Date.now() - circulation.returnersAt > RETURNERS_TTL) circulation.returners = []
}

export function clearReturners() {
  circulation.returners = []
}
