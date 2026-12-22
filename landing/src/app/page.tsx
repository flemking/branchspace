import type { Viewport } from "next";
import JsonLd from "./components/seo/JsonLd";
import HomeHeader from "./components/home/HomeHeader";
import Hero from "./components/home/Hero";
import YearEnd from "./components/home/YearEnd";
import HowItWorks from "./components/home/HowItWorks";
import { Agents, ByItself, Comparison, DeveloperData, Faq, FinalCta, Footer, OpenSource, Problem, RealNumbers, Trust } from "./components/home/Sections";
import { season } from "./content/season";
import styles from "./components/home/home.module.css";
import { faqSchema, organizationSchema, softwareSchema, websiteSchema } from "./lib/structured-data";

export const viewport: Viewport = {
  colorScheme: "dark",
  themeColor: "#212121",
};

export default function Home() {
  // Decided at build time; YearEnd and Hero check the visitor's clock again.
  const seasonal = Date.now() < season.ends;
  return (
    <div className={styles.page}>
      <JsonLd data={organizationSchema} />
      <JsonLd data={websiteSchema} />
      <JsonLd data={softwareSchema} />
      <JsonLd data={faqSchema} />
      <HomeHeader />
      <main>
        <Hero seasonal={seasonal} />
        {seasonal && <YearEnd />}
        <Problem />
        <HowItWorks />
        <ByItself />
        <Trust />
        <Agents />
        <RealNumbers />
        <DeveloperData />
        <Comparison />
        <OpenSource />
        <Faq />
        <FinalCta />
      </main>
      <Footer />
    </div>
  );
}
