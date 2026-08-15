import type { Metadata, Viewport } from "next";
import "./globals.css";
import { geistMono, geistSans } from "./fonts";
import { site } from "./content/site";
import MotionProvider from "./components/motion/MotionProvider";

export const metadata: Metadata = {
  metadataBase: new URL(site.origin),
  title: {
    default: site.title,
    template: `%s — ${site.name}`,
  },
  description: site.description,
  applicationName: site.name,
  category: "developer tools",
  creator: "Webxify",
  publisher: "Webxify",
  alternates: { canonical: "/" },
  openGraph: {
    type: "website",
    siteName: site.name,
    title: site.title,
    description: site.description,
    url: "/",
  },
  twitter: {
    card: "summary_large_image",
    title: site.title,
    description: site.description,
  },
  manifest: "/manifest.webmanifest",
  appleWebApp: { capable: true, title: site.name, statusBarStyle: "default" },
  icons: { icon: "/favicon.svg" },
};

export const viewport: Viewport = {
  colorScheme: "light",
  themeColor: "#f8f9ff",
};

export default function RootLayout({ children }: Readonly<{ children: React.ReactNode }>) {
  return (
    <html lang="en">
      <body className={`${geistSans.variable} ${geistMono.variable}`}>
        <noscript><style>{`.app-frame,.branch-row,.reclaim-orbit,.product-copy,.product-demo-wrap{opacity:1!important;transform:none!important}.branch-lines path{opacity:1!important;stroke-dasharray:none!important}.branch-lines circle{transform:scale(1)!important}.rail-track span{transform:scaleX(1)!important}`}</style></noscript>
        <MotionProvider>{children}</MotionProvider>
      </body>
    </html>
  );
}
