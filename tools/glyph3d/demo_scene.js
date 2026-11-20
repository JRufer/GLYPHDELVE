// Example film: the Warrior crosses a crypt room in the game's top-down view, the world
// tips up into the standing view, a skeleton steps out and the camera circles the duel.
export default function scene(W, { track, walk, pathTo, openSpot, nearFree }) {
  W.map = W.GD.levels.crypt;
  const [sx, sy] = openSpot(W, W.map.start);
  W.buildLevel(W.map, { around: [sx, sy], radius: 12 });
  const route = pathTo(W, nearFree(W, [sx, sy - 2]), [sx, sy + 1]);
  const hero = W.addHero('warrior', ...route[0]);
  const [kx, ky] = nearFree(W, [sx + 3, sy + 1]);
  const skel = W.addMonster('skel', kx, ky);
  W.addMonster('bat', ...nearFree(W, [sx - 2, sy - 1]));
  W.addItem('gold', ...nearFree(W, [sx + 1, sy + 2]));
  W.focus = hero;
  const heroWalk = walk(hero, route, 0.3, 0.38);
  const skelWalk = walk(skel, pathTo(W, [kx, ky], [sx + 1, sy + 1]).slice(0, -1), 4.2, 0.45);
  const stand = track([{ t: 2.0, v: 0 }, { t: 3.4, v: 1 }]);
  const cam = track([
    { t: 0, v: [0.001, 0, 12] }, { t: 2.0, v: [0.001, 0, 12] },
    { t: 3.6, v: [0.98, 0.3, 7] }, { t: 6.0, v: [1.05, 1.1, 6] }, { t: 8, v: [1.1, 1.5, 4.6] },
  ]);
  return {
    duration: 8, fps: 30,
    update(t) {
      heroWalk(t); skelWalk(t);
      W.uniforms.uStand.value = stand(t); W.uniforms.uCut.value = stand(t);
      if (t > 4) hero.lookAtX(skel.px, skel.py);
      skel.lookAtX(hero.px, hero.py);
      // a lunge and a stagger
      const k = Math.max(0, 1 - Math.abs(t - 6.6) / 0.25);
      hero.lift = 0.15 * k; hero.tilt = 18 * k * hero.faceT;
      const s = Math.max(0, 1 - Math.abs(t - 6.8) / 0.3); skel.tilt = -25 * s * skel.faceT;
      const [pol, az, dist] = cam(t);
      W.setCamera({ target: [(hero.px + (t > 4 ? skel.px : hero.px)) / 2, 0.8 * stand(t), hero.py], pol, az, dist });
    },
  };
}
