type AppIconProps = {
  size?: number;
};

export function AppIcon({ size = 28 }: AppIconProps) {
  return (
    <svg
      width={size}
      height={size}
      viewBox="0 0 100 100"
      fill="none"
      xmlns="http://www.w3.org/2000/svg"
      aria-hidden="true"
      style={{ display: "block", flexShrink: 0 }}
    >
      <rect
        width="100"
        height="100"
        rx="22"
        fill="var(--mantine-color-brand-6)"
      />
      <rect x="22.66" y="50.98" width="15.62" height="29.29" rx="3.9" fill="#ffffff" />
      <rect x="42.19" y="35.35" width="15.62" height="44.92" rx="3.9" fill="#ffffff" />
      <rect x="61.72" y="19.73" width="15.62" height="60.54" rx="3.9" fill="#ffffff" />
    </svg>
  );
}
