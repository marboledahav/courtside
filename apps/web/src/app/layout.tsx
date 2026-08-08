import type { Metadata, Viewport } from "next";
import { Inter } from "next/font/google";
import "./globals.css";

const inter = Inter({
  variable: "--font-inter",
  subsets: ["latin"],
  display: "swap",
});

const SITE_URL = process.env.NEXT_PUBLIC_SITE_URL ?? "https://droma.app";

export const metadata: Metadata = {
  metadataBase: new URL(SITE_URL),
  title: "droma — Find your next session",
  description:
    "Droma makes nearby players, coaches, courts, and open sessions visible—so getting active takes minutes, not endless coordination. Launching with tennis. Built for sport.",
  keywords: [
    "droma",
    "find tennis partner",
    "local sports app",
    "book a coach",
    "pickup sessions",
    "sports marketplace",
  ],
  openGraph: {
    title: "droma — Find your next session",
    description:
      "See who is ready to play nearby. Players, coaches, courts, and open sessions on one map. Launching with tennis.",
    url: SITE_URL,
    siteName: "droma",
    type: "website",
    locale: "en_US",
  },
  twitter: {
    card: "summary_large_image",
    title: "droma — Find your next session",
    description:
      "See who is ready to play nearby. Players, coaches, courts, and open sessions on one map.",
  },
  alternates: { canonical: "/" },
};

export const viewport: Viewport = {
  themeColor: "#0E2A1F",
  width: "device-width",
  initialScale: 1,
};

export default function RootLayout({ children }: LayoutProps<"/">) {
  return (
    <html lang="en" className={inter.variable}>
      <body>{children}</body>
    </html>
  );
}
