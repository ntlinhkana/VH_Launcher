export type ReleaseState = 'Release' | 'Beta' | 'Coming Soon'

export interface PreviewVersion {
  version: string
  publishedAt: string
  changelog: string
}

export interface PreviewHistoryItem {
  id: number
  gameId: string
  installedVersion: string
  installedAt: string
  backupDir: string
  status: 'success' | 'restored' | 'failed'
  message: string
}

export interface PreviewGame {
  id: string
  slug: string
  chapter: number
  title: string
  jpSubtitle: string
  description: string
  note: string
  vietnameseVersion: string
  credits: string
  releaseState: ReleaseState
  engineProfile: string
  steamId?: string
  coverGradient: [string, string, string]
  coverAccent: string
  coverMotif: 'moon' | 'petal' | 'prism' | 'crest'
  versions: PreviewVersion[]
}

export const RELEASE_LABELS: Record<ReleaseState, string> = {
  Release: 'Ổn định',
  Beta: 'Thử nghiệm',
  'Coming Soon': 'Sắp ra mắt',
}

export const HISTORY_STATUS_LABELS: Record<PreviewHistoryItem['status'], string> = {
  success: 'Thành công',
  restored: 'Đã gỡ cài đặt',
  failed: 'Thất bại',
}

export const MOCK_GAMES: PreviewGame[] = [
  {
    id: 'dreaminher',
    slug: 'dreaminher',
    chapter: 1,
    title: "Dreamin' Her -Boku wa, Kanojo no Yume o Miru.",
    jpSubtitle: '僕は、彼女の夢を見る。',
    description:
      'Chàng trai chìm vào giấc mơ hư ảo bên phiên bản hoàn hảo không phản bội của em.',
    note: 'Hỗ trợ đầy đủ bản Steam & bản gốc. Tự động sao lưu tệp gốc sang thư mục AppData.',
    vietnameseVersion: '1.0.2',
    credits: 'Kanarina (Dịch thuật), Hian (Kỹ thuật), HighDel4y (UI)',
    releaseState: 'Release',
    engineProfile: "Ren'Py Engine (game/)",
    steamId: '1853460',
    coverGradient: ['#10203a', '#1b3660', '#2b1b42'],
    coverAccent: '#60cdff',
    coverMotif: 'moon',
    versions: [
      {
        version: '1.0.2',
        publishedAt: '18/03/2026 21:15',
        changelog:
          '- Sửa lỗi hiển thị dấu tiếng Việt trên màn hình HiDPI 150%.\n- Tối ưu gói tài nguyên UI và hiệu đính chương 4.',
      },
      {
        version: '1.0.0',
        publishedAt: '08/03/2026 19:00',
        changelog: '- Phát hành chính thức bản Việt hóa hoàn chỉnh 100% các route.',
      },
    ],
  },
  {
    id: 'cyanotype-daydream',
    slug: 'cyanotype-daydream',
    chapter: 2,
    title: '白昼夢の青写真 — Cyanotype Daydream',
    jpSubtitle: 'The Girl Who Dreamed the World',
    description:
      'Đi qua ba giấc mơ đan xen để giải mã bí mật đằng sau cô gái Yonagi.',
    note: 'Đã kiểm thử đường dẫn Unicode tiếng Việt & tiếng Nhật.',
    vietnameseVersion: '1.1.0',
    credits: 'GekkaHima Team · QC & Font Engineering',
    releaseState: 'Release',
    engineProfile: 'Default (No Subpath)',
    steamId: '1607200',
    coverGradient: ['#0d2438', '#154d6e', '#162338'],
    coverAccent: '#56d4ff',
    coverMotif: 'prism',
    versions: [
      {
        version: '1.1.0',
        publishedAt: '22/03/2026 14:30',
        changelog: '- Bổ sung bản dịch ngoại truyện Case 0 và sửa lỗi tràn thoại.',
      },
    ],
  },
  {
    id: 'katanegai',
    slug: 'katanegai',
    chapter: 3,
    title: 'Katanegai — 片恋の記憶',
    jpSubtitle: 'Bản thử nghiệm cộng đồng',
    description:
      'Bản thử nghiệm cộng đồng tập trung hoàn thiện lời thoại chính tuyến và kiểm thử ổn định.',
    note: 'Bản Beta. Vui lòng báo lỗi cho nhóm GekkaHima khi gặp sự cố hiển thị.',
    vietnameseVersion: '0.4.0-beta',
    credits: 'Kanarina, Hian, HighDel4y',
    releaseState: 'Beta',
    engineProfile: 'Default (No Subpath)',
    coverGradient: ['#251633', '#3b2152', '#1d182b'],
    coverAccent: '#d2a8ff',
    coverMotif: 'petal',
    versions: [
      {
        version: '0.4.0-beta',
        publishedAt: '07/03/2026 10:00',
        changelog: '- Hoàn thành dịch thuật chương mở đầu và chương 1.',
      },
    ],
  },
  {
    id: 'holy-undead',
    slug: 'holy-undead',
    chapter: 4,
    title: 'Holy Undead ~Himote de Bocchi no Shirei Jutsushi ga...~',
    jpSubtitle: '聖女に転生してお友達を増やします',
    description:
      'Dự án đang trong quá trình biên dịch và kiểm thử QA. Bản vá công khai sẽ sớm ra mắt.',
    note: 'Coming Soon — chưa có bản vá công khai.',
    vietnameseVersion: '0.0.0',
    credits: 'Project Lead: GekkaHima Team',
    releaseState: 'Coming Soon',
    engineProfile: "Ren'Py Engine (game/)",
    coverGradient: ['#2c2214', '#47361c', '#1f1c18'],
    coverAccent: '#e3b341',
    coverMotif: 'crest',
    versions: [],
  },
]

export const MOCK_HISTORY: PreviewHistoryItem[] = [
  {
    id: 102,
    gameId: 'dreaminher',
    installedVersion: '1.0.2',
    installedAt: '20/03/2026 22:10',
    backupDir: 'C:\\Users\\Hian\\AppData\\Roaming\\com.gekkahima.launcher\\backups\\dreaminher\\20260320_221004',
    status: 'success',
    message: 'Cài đặt thành công 14 tệp bản dịch và giữ nguyên bản sao lưu gốc.',
  },
  {
    id: 101,
    gameId: 'dreaminher',
    installedVersion: '1.0.0',
    installedAt: '09/03/2026 19:45',
    backupDir: 'C:\\Users\\Hian\\AppData\\Roaming\\com.gekkahima.launcher\\backups\\dreaminher\\20260309_194511',
    status: 'restored',
    message: 'Đã gỡ bản Việt hóa và khôi phục 14 tệp gốc từ bản sao lưu.',
  },
]
