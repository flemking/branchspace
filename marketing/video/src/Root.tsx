import React from "react";
import { Composition } from "remotion";
import { Ad1ZeroBytes, Ad2Hidden, Ad3Agents, Ad4Simulators, Ad5PutBack, Ad6Docker, Ad7Price } from "./ads";

const formats = { "9x16": [1080, 1920], "1x1": [1080, 1080], "16x9": [1920, 1080] } as const;
type Format = keyof typeof formats;

// Each ad, its length at 30 fps, and the formats it ships in (the first is the main one).
export const ads: { id: string; component: React.FC; seconds: number; formats: Format[] }[] = [
  { id: "Ad1-ZeroBytes", component: Ad1ZeroBytes, seconds: 30, formats: ["9x16", "16x9"] },
  { id: "Ad2-Hidden", component: Ad2Hidden, seconds: 20, formats: ["9x16", "1x1"] },
  { id: "Ad3-Agents", component: Ad3Agents, seconds: 30, formats: ["16x9", "9x16"] },
  { id: "Ad4-Simulators", component: Ad4Simulators, seconds: 15, formats: ["9x16", "1x1"] },
  { id: "Ad5-PutBack", component: Ad5PutBack, seconds: 30, formats: ["16x9", "1x1"] },
  { id: "Ad6-Docker", component: Ad6Docker, seconds: 20, formats: ["16x9", "9x16"] },
  { id: "Ad7-Price", component: Ad7Price, seconds: 15, formats: ["1x1", "9x16", "16x9"] },
];

export const Root: React.FC = () => (
  <>
    {ads.flatMap((ad) =>
      ad.formats.map((format) => (
        <Composition
          key={`${ad.id}-${format}`}
          id={`${ad.id}-${format}`}
          component={ad.component}
          durationInFrames={ad.seconds * 30}
          fps={30}
          width={formats[format][0]}
          height={formats[format][1]}
        />
      )),
    )}
  </>
);
