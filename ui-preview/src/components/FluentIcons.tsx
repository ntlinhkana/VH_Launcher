import type { SVGProps } from 'react'

export interface IconProps extends SVGProps<SVGSVGElement> {
  size?: number
}

export function BrandCrescentIcon({ size = 16, ...props }: IconProps) {
  return (
    <svg width={size} height={size} viewBox="0 0 20 20" fill="none" stroke="currentColor" strokeWidth="1.5" strokeLinecap="round" strokeLinejoin="round" aria-hidden="true" {...props}>
      <path d="M13.8 14.5A6.2 6.2 0 0 1 8.5 4.2a6.4 6.4 0 1 0 7.3 9.7 5.8 5.8 0 0 1-2 .6Z" />
    </svg>
  )
}

export function LibraryIcon({ size = 16, ...props }: IconProps) {
  return (
    <svg width={size} height={size} viewBox="0 0 20 20" fill="none" stroke="currentColor" strokeWidth="1.5" strokeLinecap="round" strokeLinejoin="round" aria-hidden="true" {...props}>
      <rect x="3" y="3" width="6" height="6" rx="1.5" />
      <rect x="11" y="3" width="6" height="6" rx="1.5" />
      <rect x="3" y="11" width="6" height="6" rx="1.5" />
      <rect x="11" y="11" width="6" height="6" rx="1.5" />
    </svg>
  )
}

export function GamepadIcon({ size = 16, ...props }: IconProps) {
  return (
    <svg width={size} height={size} viewBox="0 0 20 20" fill="none" stroke="currentColor" strokeWidth="1.5" strokeLinecap="round" strokeLinejoin="round" aria-hidden="true" {...props}>
      <path d="M5 6h10a4 4 0 0 1 3.9 4.8l-1 5A3 3 0 0 1 15 18h-1a2 2 0 0 1-1.8-1.1L11 14H9l-1.2 2.9A2 2 0 0 1 6 18H5a3 3 0 0 1-2.9-2.2l-1-5A4 4 0 0 1 5 6z" />
      <path d="M6 10h4" />
      <path d="M8 8v4" />
      <circle cx="14" cy="10" r="0.75" fill="currentColor" />
      <circle cx="12.5" cy="12" r="0.75" fill="currentColor" />
    </svg>
  )
}

export function SettingsFluentIcon({ size = 16, ...props }: IconProps) {
  return (
    <svg width={size} height={size} viewBox="0 0 20 20" fill="none" stroke="currentColor" strokeWidth="1.5" strokeLinecap="round" strokeLinejoin="round" aria-hidden="true" {...props}>
      <circle cx="10" cy="10" r="3" />
      <path d="M16.2 12.3a1.2 1.2 0 0 0 .25 1.32l.05.05a1.44 1.44 0 1 1-2.04 2.04l-.05-.05a1.2 1.2 0 0 0-1.32-.25 1.2 1.2 0 0 0-.73 1.1v.14a1.44 1.44 0 1 1-2.88 0v-.14a1.2 1.2 0 0 0-.74-1.1 1.2 1.2 0 0 0-1.31.25l-.05.05a1.44 1.44 0 1 1-2.04-2.04l.05-.05a1.2 1.2 0 0 0 .25-1.32 1.2 1.2 0 0 0-1.1-.73H3.44a1.44 1.44 0 0 1 0-2.88h.14a1.2 1.2 0 0 0 1.1-.74 1.2 1.2 0 0 0-.25-1.31l-.05-.05a1.44 1.44 0 1 1 2.04-2.04l.05.05a1.2 1.2 0 0 0 1.32.25 1.2 1.2 0 0 0 .73-1.1V3.44a1.44 1.44 0 1 1 2.88 0v.14a1.2 1.2 0 0 0 .74 1.1 1.2 1.2 0 0 0 1.31-.25l.05-.05a1.44 1.44 0 1 1 2.04 2.04l-.05.05a1.2 1.2 0 0 0-.25 1.32 1.2 1.2 0 0 0 1.1.73h.14a1.44 1.44 0 0 1 0 2.88h-.14a1.2 1.2 0 0 0-1.1.74z" />
    </svg>
  )
}

export function FolderOpenIcon({ size = 16, ...props }: IconProps) {
  return (
    <svg width={size} height={size} viewBox="0 0 20 20" fill="none" stroke="currentColor" strokeWidth="1.5" strokeLinecap="round" strokeLinejoin="round" aria-hidden="true" {...props}>
      <path d="M3 6.5A1.5 1.5 0 0 1 4.5 5h3.586a1.5 1.5 0 0 1 1.06.44l1.308 1.308A1.5 1.5 0 0 0 11.514 7.2H15.5A1.5 1.5 0 0 1 17 8.7V9" />
      <path d="M3.7 9h12.6a1.5 1.5 0 0 1 1.48 1.77l-.9 5A1.5 1.5 0 0 1 15.4 17H4.6a1.5 1.5 0 0 1-1.48-1.23l-.9-5A1.5 1.5 0 0 1 3.7 9z" />
    </svg>
  )
}

export function PlayOutlineIcon({ size = 16, ...props }: IconProps) {
  return (
    <svg width={size} height={size} viewBox="0 0 20 20" fill="none" stroke="currentColor" strokeWidth="1.5" strokeLinecap="round" strokeLinejoin="round" aria-hidden="true" {...props}>
      <path d="M6.5 4.8l9 5.2-9 5.2V4.8z" />
    </svg>
  )
}

export function SteamOutlineIcon({ size = 16, ...props }: IconProps) {
  return (
    <svg width={size} height={size} viewBox="0 0 20 20" fill="none" stroke="currentColor" strokeWidth="1.5" strokeLinecap="round" strokeLinejoin="round" aria-hidden="true" {...props}>
      <circle cx="10" cy="10" r="7.5" />
      <circle cx="13" cy="8" r="2" />
      <circle cx="7.5" cy="13" r="1.5" />
      <path d="M11.3 9.2L8.7 11.8" />
      <path d="M2.8 11.2l3.4 1.3" />
    </svg>
  )
}

export function InfoFluentIcon({ size = 16, ...props }: IconProps) {
  return (
    <svg width={size} height={size} viewBox="0 0 20 20" fill="none" stroke="currentColor" strokeWidth="1.5" strokeLinecap="round" strokeLinejoin="round" aria-hidden="true" {...props}>
      <circle cx="10" cy="10" r="7.5" />
      <line x1="10" y1="9" x2="10" y2="14" />
      <circle cx="10" cy="6.5" r="0.75" fill="currentColor" />
    </svg>
  )
}

export function ArrowLeftFluentIcon({ size = 16, ...props }: IconProps) {
  return (
    <svg width={size} height={size} viewBox="0 0 20 20" fill="none" stroke="currentColor" strokeWidth="1.5" strokeLinecap="round" strokeLinejoin="round" aria-hidden="true" {...props}>
      <path d="M15 10H5" />
      <path d="M9.5 5.5L5 10l4.5 4.5" />
    </svg>
  )
}

export function RefreshFluentIcon({ size = 16, ...props }: IconProps) {
  return (
    <svg width={size} height={size} viewBox="0 0 20 20" fill="none" stroke="currentColor" strokeWidth="1.5" strokeLinecap="round" strokeLinejoin="round" aria-hidden="true" {...props}>
      <path d="M3.5 10a6.5 6.5 0 0 1 11.2-4.5L16.5 7" />
      <path d="M16.5 3.5v3.5h-3.5" />
      <path d="M16.5 10a6.5 6.5 0 0 1-11.2 4.5L3.5 13" />
      <path d="M3.5 16.5V13h3.5" />
    </svg>
  )
}

export function TagFluentIcon({ size = 16, ...props }: IconProps) {
  return (
    <svg width={size} height={size} viewBox="0 0 20 20" fill="none" stroke="currentColor" strokeWidth="1.5" strokeLinecap="round" strokeLinejoin="round" aria-hidden="true" {...props}>
      <path d="M10.5 3H5a2 2 0 0 0-2 2v5.5a2 2 0 0 0 .59 1.41l6.5 6.5a2 2 0 0 0 2.82 0l4.5-4.5a2 2 0 0 0 0-2.82l-6.5-6.5A2 2 0 0 0 9.5 3H5z" />
      <circle cx="6.5" cy="6.5" r="1" fill="currentColor" />
    </svg>
  )
}

export function DesktopFluentIcon({ size = 16, ...props }: IconProps) {
  return (
    <svg width={size} height={size} viewBox="0 0 20 20" fill="none" stroke="currentColor" strokeWidth="1.5" strokeLinecap="round" strokeLinejoin="round" aria-hidden="true" {...props}>
      <rect x="2.5" y="3" width="15" height="10" rx="1.5" />
      <line x1="10" y1="13" x2="10" y2="16.5" />
      <line x1="6.5" y1="16.5" x2="13.5" y2="16.5" />
    </svg>
  )
}

export function ExternalLinkFluentIcon({ size = 16, ...props }: IconProps) {
  return (
    <svg width={size} height={size} viewBox="0 0 20 20" fill="none" stroke="currentColor" strokeWidth="1.5" strokeLinecap="round" strokeLinejoin="round" aria-hidden="true" {...props}>
      <path d="M12.5 3.5H16.5V7.5" />
      <path d="M8.5 11.5L16.5 3.5" />
      <path d="M14.5 10.5V15.5A1 1 0 0 1 13.5 16.5H4.5A1 1 0 0 1 3.5 15.5V6.5A1 1 0 0 1 4.5 5.5H9.5" />
    </svg>
  )
}

export function ShieldAlertIcon({ size = 16, ...props }: IconProps) {
  return (
    <svg width={size} height={size} viewBox="0 0 20 20" fill="none" stroke="currentColor" strokeWidth="1.5" strokeLinecap="round" strokeLinejoin="round" aria-hidden="true" {...props}>
      <path d="M10 2.5l6.5 2.5v4.8c0 3.7-2.6 6.8-6.5 7.7-3.9-.9-6.5-4-6.5-7.7V5L10 2.5z" />
      <line x1="10" y1="7" x2="10" y2="10.8" />
      <circle cx="10" cy="13.4" r="0.6" fill="currentColor" />
    </svg>
  )
}

export function WifiOffIcon({ size = 16, ...props }: IconProps) {
  return (
    <svg width={size} height={size} viewBox="0 0 20 20" fill="none" stroke="currentColor" strokeWidth="1.5" strokeLinecap="round" strokeLinejoin="round" aria-hidden="true" {...props}>
      <path d="M3 3l14 14" />
      <path d="M7.5 12.6a3.8 3.8 0 0 1 4.7-.2" />
      <path d="M4.8 9.8a7.4 7.4 0 0 1 4.1-1.9" />
      <path d="M13 8.3c.8.3 1.6.8 2.2 1.5" />
      <circle cx="10" cy="15.5" r="0.8" fill="currentColor" />
    </svg>
  )
}
