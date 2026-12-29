import type { PreviewGame } from '../data/mockGames'

export function CoverArt({ game, className = '' }: { game: PreviewGame; className?: string }) {
  const [c1, c2, c3] = game.coverGradient
  const id = `grad-${game.id}`
  return (
    <svg
      viewBox="0 0 480 270"
      preserveAspectRatio="xMidYMid slice"
      className={className}
      role="img"
      aria-label={game.title}
    >
      <defs>
        <linearGradient id={id} x1="0%" y1="0%" x2="100%" y2="100%">
          <stop offset="0%" stopColor={c1} />
          <stop offset="55%" stopColor={c2} />
          <stop offset="100%" stopColor={c3} />
        </linearGradient>
        <radialGradient id={`${id}-glow`} cx="74%" cy="32%" r="55%">
          <stop offset="0%" stopColor={game.coverAccent} stopOpacity="0.45" />
          <stop offset="100%" stopColor={game.coverAccent} stopOpacity="0" />
        </radialGradient>
      </defs>
      <rect width="480" height="270" fill={`url(#${id})`} />
      <rect width="480" height="270" fill={`url(#${id}-glow)`} />

      {game.coverMotif === 'moon' && (
        <g opacity="0.85">
          <circle cx="350" cy="92" r="52" fill={game.coverAccent} fillOpacity="0.18" />
          <circle cx="350" cy="92" r="36" fill={game.coverAccent} fillOpacity="0.32" />
          <circle cx="364" cy="84" r="32" fill={c2} />
          <path d="M0 218 Q130 165 260 202 T480 184 L480 270 L0 270 Z" fill="#09101d" fillOpacity="0.65" />
        </g>
      )}
      {game.coverMotif === 'prism' && (
        <g opacity="0.85">
          <polygon points="340,36 420,175 260,175" fill="none" stroke={game.coverAccent} strokeOpacity="0.45" strokeWidth="2" />
          <polygon points="315,68 388,195 242,195" fill={game.coverAccent} fillOpacity="0.12" />
          <line x1="20" y1="220" x2="460" y2="96" stroke={game.coverAccent} strokeOpacity="0.32" strokeWidth="1.5" />
        </g>
      )}
      {game.coverMotif === 'petal' && (
        <g opacity="0.85">
          <ellipse cx="330" cy="90" rx="68" ry="26" transform="rotate(-24 330 90)" fill={game.coverAccent} fillOpacity="0.22" />
          <ellipse cx="362" cy="126" rx="54" ry="20" transform="rotate(18 362 126)" fill={game.coverAccent} fillOpacity="0.16" />
          <circle cx="115" cy="72" r="2.5" fill="#ffffff" fillOpacity="0.55" />
          <circle cx="195" cy="54" r="1.8" fill="#ffffff" fillOpacity="0.4" />
        </g>
      )}
      {game.coverMotif === 'crest' && (
        <g opacity="0.85">
          <rect x="298" y="54" width="96" height="96" rx="18" transform="rotate(45 346 102)" fill="none" stroke={game.coverAccent} strokeOpacity="0.42" strokeWidth="2" />
          <circle cx="346" cy="102" r="24" fill={game.coverAccent} fillOpacity="0.2" />
        </g>
      )}

      <text x="22" y="246" fill="#ffffff" fillOpacity="0.82" fontSize="14" fontWeight="600" fontFamily="Segoe UI Variable Display, Segoe UI, Yu Gothic UI, sans-serif">
        {game.jpSubtitle}
      </text>
    </svg>
  )
}
