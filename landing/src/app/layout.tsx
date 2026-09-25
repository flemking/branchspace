import type { Metadata, Viewport } from "next";
import "./globals.css";
import { geistMono, geistSans } from "./fonts";
import { site } from "./content/site";
import MotionProvider from "./components/motion/MotionProvider";
import { webAnalyticsToken } from "./content/site";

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
  // Ownership proofs for Google Search Console and Bing Webmaster Tools. Keep them: removing one unverifies the site.
  verification: {
    google: "K1tqXkqgEpbLcGadmT9Wh7aH5MayILuPsWfwX3njoDo",
    other: { "msvalidate.01": "D3835A6026657E2880C040D949B30CE6" },
  },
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
  icons: { icon: "/assets/branchspace-icon.png" },
};

export const viewport: Viewport = {
  colorScheme: "light",
  themeColor: "#f8f9ff",
};

export default function RootLayout({ children }: Readonly<{ children: React.ReactNode }>) {
  return (
    <html lang="en">
      <body className={`${geistSans.variable} ${geistMono.variable}`}>
        <noscript><style>{`.hero-lifecycle-art,.app-frame,.generated-illustration,.lifecycle-art-frame,.product-copy,.product-demo-wrap{opacity:1!important;transform:none!important}`}</style></noscript>
        <MotionProvider>{children}</MotionProvider>
        {webAnalyticsToken && (
          <script defer src="https://static.cloudflareinsights.com/beacon.min.js" data-cf-beacon={JSON.stringify({ token: webAnalyticsToken })} />
        )}
      </body>
    </html>
  );
}
