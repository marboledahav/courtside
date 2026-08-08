import { Nav } from "@/components/Nav";
import { Footer } from "@/components/Footer";
import { Hero } from "@/components/sections/Hero";
import { Network } from "@/components/sections/Network";
import { HowItWorks } from "@/components/sections/HowItWorks";
import { ModesMap } from "@/components/sections/ModesMap";
import { Marketplace } from "@/components/sections/Marketplace";
import { MultiSport } from "@/components/sections/MultiSport";
import { Passport } from "@/components/sections/Passport";
import { Mission } from "@/components/sections/Mission";
import { FinalCta } from "@/components/sections/FinalCta";
import { SceneMount } from "@/three/SceneMount";

export default function Home() {
  return (
    <>
      <a className="skip-link" href="#main">
        Skip to content
      </a>
      <SceneMount />
      <Nav />
      <main id="main">
        <Hero />
        <Network />
        <HowItWorks />
        <ModesMap />
        <Marketplace />
        <MultiSport />
        <Passport />
        <Mission />
        <FinalCta />
      </main>
      <Footer />
    </>
  );
}
