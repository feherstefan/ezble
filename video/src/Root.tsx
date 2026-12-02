import React from "react";
import { Composition } from "remotion";
import { FPS } from "./theme";
import { Gen, Timeline, totalFrames } from "./Timeline";
import { promoScenes } from "./scenes/Promo";
import { devScenes } from "./scenes/Dev";
import promo from "./generated/promo.json";
import dev from "./generated/dev.json";

// The promo runs tighter between lines and has a music bed that ducks under the voice.
const PROMO_TAIL = 6;
const PROMO_MUSIC = { src: "music/promo.mp3", volume: 0.55, ducked: 0.16 };
const Promo: React.FC<{ captions: boolean }> = ({ captions }) => (
  <Timeline gen={promo as Gen} scenes={promoScenes} captions={captions} tail={PROMO_TAIL} music={PROMO_MUSIC} />
);
const Dev: React.FC<{ captions: boolean }> = ({ captions }) => <Timeline gen={dev as Gen} scenes={devScenes} captions={captions} />;

export const Root: React.FC = () => (
  <>
    <Composition id="EZBLEPromo" component={Promo} durationInFrames={totalFrames(promo as Gen, PROMO_TAIL, true)} fps={FPS} width={1920} height={1080} defaultProps={{ captions: true }} />
    <Composition id="EZBLEDev" component={Dev} durationInFrames={totalFrames(dev as Gen)} fps={FPS} width={1920} height={1080} defaultProps={{ captions: true }} />
  </>
);
