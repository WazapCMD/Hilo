// Hilo en 3D : l'île de l'icône (sable, herbe, palmier, lagon, nuages), construite en code.
// Rendu seulement quand le canvas est visible ; image fixe si l'appareil demande moins d'animations.
import * as THREE from './vendor/three.module.js';

const COULEURS = {
  sable: 0xe6c88f, sableFonce: 0xc9a46a, herbe: 0x63bd3c, herbeFoncee: 0x3f9a2a,
  feuille: 0x4cae33, tronc: 0xa8743f, troncFonce: 0x7d5229, noix: 0x6b4423,
  lagon: 0x2ad4e6, lagonProfond: 0x0e86b0, ecume: 0xf2fbff, nuage: 0xffffff,
};

const TACTILE = matchMedia('(pointer: coarse)').matches;
const CALME = matchMedia('(prefers-reduced-motion: reduce)').matches;

export function creerIle(canvas) {
  let renderer;
  try {
    renderer = new THREE.WebGLRenderer({ canvas, antialias: devicePixelRatio < 2, alpha: true, powerPreference: 'high-performance' });
  } catch {
    return null;
  }
  renderer.setPixelRatio(Math.min(devicePixelRatio, TACTILE ? 1.5 : 2));
  renderer.outputColorSpace = THREE.SRGBColorSpace;
  renderer.toneMapping = THREE.ACESFilmicToneMapping;
  renderer.toneMappingExposure = 1.05;
  renderer.shadowMap.enabled = !TACTILE;
  renderer.shadowMap.type = THREE.PCFSoftShadowMap;

  const scene = new THREE.Scene();
  const camera = new THREE.PerspectiveCamera(30, 1, 0.1, 100);
  camera.position.set(0, 2.5, 8.6);
  camera.lookAt(0, 0.55, 0);

  // Lumière : ciel bleu nuit, soleil chaud, contre-jour turquoise comme le halo de l'icône
  scene.add(new THREE.HemisphereLight(0xcdefff, 0x0a1a33, 1.5));
  const soleil = new THREE.DirectionalLight(0xfff1d6, 2.6);
  soleil.position.set(4, 8, 5);
  soleil.castShadow = true;
  soleil.shadow.mapSize.set(1024, 1024);
  Object.assign(soleil.shadow.camera, { left: -4, right: 4, top: 4, bottom: -4, near: 1, far: 25 });
  soleil.shadow.bias = -0.0005;
  scene.add(soleil);
  const contre = new THREE.DirectionalLight(0x3be3ff, 2.2);
  contre.position.set(-5, 2, -6);
  scene.add(contre);

  const mat = (color, options = {}) => new THREE.MeshStandardMaterial({ color, roughness: 0.85, ...options });
  const ombre = (mesh) => { mesh.castShadow = true; mesh.receiveShadow = true; return mesh; };

  const monde = new THREE.Group();
  scene.add(monde);
  const ile = new THREE.Group();
  monde.add(ile);

  // Lagon : disque dont la surface ondule, et un anneau d'écume
  const eauGeo = new THREE.CircleGeometry(2.55, 96, 0, Math.PI * 2);
  eauGeo.rotateX(-Math.PI / 2);
  const eauBase = Float32Array.from(eauGeo.attributes.position.array);
  const eau = new THREE.Mesh(eauGeo, new THREE.MeshPhysicalMaterial({
    color: COULEURS.lagon, roughness: 0.12, metalness: 0, transparent: true, opacity: 0.82,
    clearcoat: 1, clearcoatRoughness: 0.08, emissive: COULEURS.lagonProfond, emissiveIntensity: 0.35,
  }));
  eau.receiveShadow = true;
  ile.add(eau);
  const bord = new THREE.Mesh(new THREE.CylinderGeometry(2.55, 2.3, 0.32, 96, 1, true),
    new THREE.MeshPhysicalMaterial({ color: COULEURS.lagonProfond, roughness: 0.2, transparent: true, opacity: 0.7,
      emissive: COULEURS.lagonProfond, emissiveIntensity: 0.4, side: THREE.DoubleSide }));
  bord.position.y = -0.16;
  ile.add(bord);
  const ecume = new THREE.Mesh(new THREE.TorusGeometry(1.62, 0.055, 12, 96), mat(COULEURS.ecume, { roughness: 0.4, transparent: true, opacity: 0.85 }));
  ecume.rotation.x = Math.PI / 2;
  ecume.position.y = 0.04;
  ile.add(ecume);

  // Plage et colline d'herbe
  const plage = ombre(new THREE.Mesh(new THREE.CylinderGeometry(1.6, 1.85, 0.32, 64), mat(COULEURS.sable, { roughness: 0.95 })));
  plage.position.y = 0.06;
  ile.add(plage);
  const colline = ombre(new THREE.Mesh(new THREE.SphereGeometry(1.42, 64, 24, 0, Math.PI * 2, 0, Math.PI / 2), mat(COULEURS.herbe)));
  colline.scale.y = 0.42;
  colline.position.y = 0.2;
  ile.add(colline);
  for (const [x, z, s] of [[0.75, 0.55, 0.26], [-0.85, 0.35, 0.2], [0.3, -0.8, 0.22], [-0.45, 0.85, 0.16]]) {
    const touffe = ombre(new THREE.Mesh(new THREE.IcosahedronGeometry(s, 1), mat(COULEURS.herbeFoncee, { flatShading: true })));
    touffe.scale.y = 0.7;
    touffe.position.set(x, 0.42 + (1.42 - Math.hypot(x, z)) * 0.18, z);
    ile.add(touffe);
  }

  // Palmier : tronc courbé, anneaux, palmes qui retombent, noix de coco
  const palmier = new THREE.Group();
  palmier.position.set(0.05, 0.72, 0.05);
  ile.add(palmier);
  const courbe = new THREE.CatmullRomCurve3([
    new THREE.Vector3(0, 0, 0), new THREE.Vector3(0.12, 0.8, 0.05), new THREE.Vector3(0.38, 1.6, 0.08), new THREE.Vector3(0.62, 2.25, 0.1),
  ]);
  palmier.add(ombre(new THREE.Mesh(new THREE.TubeGeometry(courbe, 40, 0.13, 16), mat(COULEURS.tronc, { roughness: 0.9 }))));
  for (let i = 1; i < 10; i++) {
    const t = i / 10;
    const anneau = new THREE.Mesh(new THREE.TorusGeometry(0.115 - t * 0.012, 0.025, 6, 18), mat(COULEURS.troncFonce));
    anneau.position.copy(courbe.getPoint(t));
    anneau.lookAt(anneau.position.clone().add(courbe.getTangent(t)));
    palmier.add(anneau);
  }
  const sommet = courbe.getPoint(1);
  const palme = (longueur) => {
    const geo = new THREE.PlaneGeometry(longueur, 0.66, 16, 4);
    const p = geo.attributes.position;
    for (let i = 0; i < p.count; i++) {
      const t = p.getX(i) / longueur + 0.5;               // 0 à la base, 1 au bout
      const largeur = Math.pow(Math.sin(Math.PI * Math.min(1, t * 1.05)), 0.8);
      const y = p.getY(i) * largeur;
      p.setXYZ(i, t * longueur, -0.55 * t * t * longueur + Math.abs(y) * 0.35, y);
    }
    geo.computeVertexNormals();
    return ombre(new THREE.Mesh(geo, mat(COULEURS.feuille, { side: THREE.DoubleSide, roughness: 0.7 })));
  };
  const palmes = new THREE.Group();
  palmes.position.copy(sommet);
  palmier.add(palmes);
  for (let i = 0; i < 9; i++) {
    const feuille = palme(1.4 + (i % 2) * 0.3);
    const pivot = new THREE.Group();
    pivot.rotation.y = (i / 9) * Math.PI * 2 + 0.2;
    pivot.rotation.z = 0.35 + (i % 3) * 0.08;
    pivot.add(feuille);
    palmes.add(pivot);
  }
  for (let i = 0; i < 3; i++) {
    const noix = ombre(new THREE.Mesh(new THREE.SphereGeometry(0.1, 16, 12), mat(COULEURS.noix, { roughness: 0.6 })));
    const a = (i / 3) * Math.PI * 2;
    noix.position.set(sommet.x + Math.cos(a) * 0.12, sommet.y - 0.12, sommet.z + Math.sin(a) * 0.12);
    palmier.add(noix);
  }

  // Nuages : boules blanches qui flottent de chaque côté
  const nuage = (x, y, z, s) => {
    const g = new THREE.Group();
    const blanc = mat(COULEURS.nuage, { roughness: 1, emissive: 0xbfe8ff, emissiveIntensity: 0.18 });
    for (const [dx, dy, r] of [[0, 0, 0.42], [0.42, -0.08, 0.32], [-0.42, -0.1, 0.3], [0.15, 0.2, 0.3]]) {
      const b = new THREE.Mesh(new THREE.SphereGeometry(r, 24, 16), blanc);
      b.position.set(dx, dy, 0);
      b.scale.y = 0.85;
      g.add(b);
    }
    g.position.set(x, y, z);
    g.scale.setScalar(s);
    monde.add(g);
    return g;
  };
  const nuages = [nuage(-2.6, 2.75, -0.6, 1.05), nuage(2.5, 2.15, -0.3, 0.8)];

  // Interaction : l'île s'incline vers le pointeur
  const vise = { x: 0, y: 0 };
  const actuel = { x: 0, y: 0 };
  const suivre = (event) => {
    const box = canvas.getBoundingClientRect();
    vise.x = ((event.clientX - box.left) / box.width - 0.5) * 2;
    vise.y = ((event.clientY - box.top) / box.height - 0.5) * 2;
    reveiller();
  };
  window.addEventListener('pointermove', suivre, { passive: true });

  const taille = () => {
    const { width, height } = canvas.getBoundingClientRect();
    if (!width || !height) return;
    renderer.setSize(width, height, false);
    camera.aspect = width / height;
    // Sur un écran étroit, reculer pour garder les nuages dans le cadre
    camera.position.z = camera.aspect < 1 ? 11.5 : 8.6;
    camera.updateProjectionMatrix();
  };
  new ResizeObserver(() => { taille(); dessiner(performance.now()); }).observe(canvas);

  const debut = performance.now();
  const ondes = (t) => {
    const p = eauGeo.attributes.position;
    for (let i = 0; i < p.count; i++) {
      const x = eauBase[i * 3], z = eauBase[i * 3 + 2];
      const r = Math.hypot(x, z);
      p.setY(i, r < 1.6 ? -0.02 : Math.sin(r * 5 - t * 1.8) * 0.035 * Math.min(1, (r - 1.6) * 2));
    }
    p.needsUpdate = true;
  };

  function dessiner(now) {
    const t = (now - debut) / 1000;
    // Arrivée : l'île monte et grandit pendant la première seconde
    const entree = CALME ? 1 : Math.min(1, t / 1.2);
    const ressort = 1 - Math.pow(1 - entree, 3) * Math.cos(entree * 4.5);
    monde.scale.setScalar(0.55 + 0.45 * ressort);
    monde.position.y = (1 - ressort) * -1.2 + (CALME ? 0 : Math.sin(t * 1.1) * 0.08);

    actuel.x += (vise.x - actuel.x) * 0.06;
    actuel.y += (vise.y - actuel.y) * 0.06;
    ile.rotation.y = (CALME ? 0.5 : t * 0.18) + actuel.x * 0.45;
    monde.rotation.x = actuel.y * 0.12;
    monde.rotation.z = -actuel.x * 0.05;
    if (!CALME) {
      palmes.rotation.z = Math.sin(t * 1.4) * 0.04;
      palmes.rotation.x = Math.cos(t * 1.1) * 0.03;
      nuages[0].position.y = 2.75 + Math.sin(t * 0.8) * 0.12;
      nuages[1].position.y = 2.15 + Math.sin(t * 0.9 + 1.5) * 0.1;
      ondes(t);
    }
    renderer.render(scene, camera);
  }

  // Boucle : seulement si visible et onglet actif
  let visible = true;
  let frame = 0;
  const boucle = (now) => {
    frame = 0;
    dessiner(now);
    if (visible && !document.hidden && !CALME) frame = requestAnimationFrame(boucle);
  };
  function reveiller() {
    if (!frame && visible && !document.hidden) frame = requestAnimationFrame(boucle);
  }
  new IntersectionObserver(([entree]) => { visible = entree.isIntersecting; reveiller(); }).observe(canvas);
  document.addEventListener('visibilitychange', reveiller);

  taille();
  reveiller();
  return { renderer };
}
