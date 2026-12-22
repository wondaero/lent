import { createRouter, createWebHistory } from 'vue-router'
import { session } from '@/stores/auth'
import { LIBRARY_NAME } from '@/lib/constants'
import AdminLayout from '@/layouts/AdminLayout.vue'

// 페이지는 모두 지연 로딩 → 초기 번들 최소화
const routes = [
  { path: '/login', name: 'login', component: () => import('@/pages/LoginPage.vue'), meta: { public: true } },
  {
    path: '/',
    component: AdminLayout,
    children: [
      { path: '', name: 'dashboard', component: () => import('@/pages/DashboardPage.vue'), meta: { title: '대시보드' } },
      // 대출·반납은 메뉴를 나눴지만 화면 코드는 하나(mode만 다름). 옛 주소 /circulation은 대출로
      { path: 'loan', name: 'loan', component: () => import('@/pages/CirculationPage.vue'), props: { mode: 'loan' }, meta: { title: '대출' } },
      { path: 'return', name: 'return', component: () => import('@/pages/CirculationPage.vue'), props: { mode: 'return' }, meta: { title: '반납' } },
      { path: 'circulation', redirect: (to) => ({ path: '/loan', query: to.query }) },
      { path: 'books', name: 'books', component: () => import('@/pages/books/BookListPage.vue'), meta: { title: '도서 목록' } },
      { path: 'books/new', name: 'bookNew', component: () => import('@/pages/books/BookFormPage.vue'), meta: { title: '도서 등록' } },
      { path: 'books/:id', name: 'bookEdit', component: () => import('@/pages/books/BookFormPage.vue'), props: true, meta: { title: '도서 정보' } },
      { path: 'members', name: 'members', component: () => import('@/pages/members/MemberListPage.vue'), meta: { title: '회원 목록' } },
      { path: 'members/new', name: 'memberNew', component: () => import('@/pages/members/MemberFormPage.vue'), meta: { title: '회원 등록' } },
      { path: 'members/:id', name: 'memberEdit', component: () => import('@/pages/members/MemberFormPage.vue'), props: true, meta: { title: '회원 정보' } },
      { path: 'loans', name: 'loans', component: () => import('@/pages/LoanListPage.vue'), meta: { title: '대출 기록' } },
      { path: 'posts', name: 'posts', component: () => import('@/pages/posts/PostListPage.vue'), meta: { title: '게시판' } },
      { path: 'posts/new', name: 'postNew', component: () => import('@/pages/posts/PostFormPage.vue'), meta: { title: '글쓰기' } },
      { path: 'posts/:id', name: 'postEdit', component: () => import('@/pages/posts/PostFormPage.vue'), props: true, meta: { title: '게시글' } },
      { path: 'print', name: 'print', component: () => import('@/pages/PrintPage.vue'), meta: { title: '라벨 출력' } },
      { path: 'settings', name: 'settings', component: () => import('@/pages/SettingsPage.vue'), meta: { title: '설정' } },
    ],
  },
  { path: '/:pathMatch(.*)*', redirect: '/' },
]

// 업무 화면은 /admin 아래(/는 이용자용 메인). 경로는 이 기준 주소에 대한 상대 경로라 화면 코드는 그대로
const router = createRouter({ history: createWebHistory('/admin/'), routes })

router.beforeEach((to) => {
  // 로그인 후 원래 가려던 화면으로 돌아가게 next를 붙인다. 첫 화면은 어차피 기본값이라 생략(주소 깔끔하게)
  if (!to.meta.public && !session.user) return { name: 'login', query: to.fullPath === '/' ? {} : { next: to.fullPath } }
  if (to.name === 'login' && session.user) return { name: 'dashboard' }
})

router.afterEach((to) => {
  document.title = to.meta.title ? `${to.meta.title} · ${LIBRARY_NAME}` : LIBRARY_NAME
})

export default router
