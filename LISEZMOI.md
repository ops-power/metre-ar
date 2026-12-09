# Métré AR : mesurer un chantier en posant des points avec l'iPhone

Cette app iPhone (ARKit, LiDAR) mesure les distances, le périmètre, l'aire, la profondeur
et le volume à partir de points posés avec la caméra.

## Utilisation
1. Ouvrez l'app et bougez lentement le téléphone vers le sol jusqu'à ce que le viseur devienne jaune.
2. **Contour** : visez chaque coin de la zone et appuyez sur **+**, en faisant le tour dans l'ordre.
   La longueur de chaque côté s'affiche. L'aire et le périmètre se calculent dès le 3e point.
3. **Profondeur** : visez le fond et appuyez sur **+**. Chaque point est mesuré à la verticale,
   par rapport au niveau moyen du contour. Avec plusieurs points, l'app prend la moyenne.
   Vous pouvez aussi entrer la profondeur à la main dans **Résultats**.
4. **Résultats** : on y règle le pourcentage de pertes et le matériau. L'app donne le volume
   (m³, pi³, vg³) et le poids en tonnes, puis vous enregistrez dans le projet avec une photo.
5. **Projet** : le total de toutes les sections, et le bouton **Partager** pour envoyer le résumé.

## Installer sur l'iPhone depuis Windows (sans Mac)
1. Sur GitHub, ouvrez l'onglet **Actions**, puis la dernière compilation marquée d'un crochet vert.
2. En bas de la page, dans **Artifacts**, téléchargez **MetreAR-ipa** et décompressez-le.
   Vous obtenez le fichier `MetreAR.ipa`.
3. Installez **iTunes depuis le site d'Apple** (pas la version du Microsoft Store),
   puis **Sideloadly** (sideloadly.io).
4. Branchez l'iPhone en USB et acceptez **« Se fier à cet ordinateur »**.
5. Dans Sideloadly, glissez `MetreAR.ipa`, entrez votre identifiant Apple, puis appuyez sur **Start**.
   Entrez le code à deux facteurs s'il est demandé.
6. Sur l'iPhone, activez **Réglages > Confidentialité et sécurité > Mode développeur**,
   puis redémarrez.
7. Allez dans **Réglages > Général > VPN et gestion de l'appareil**, touchez votre identifiant,
   puis **Faire confiance**.
8. Ouvrez l'app et autorisez la caméra.

Avec un identifiant Apple gratuit, l'app expire après 7 jours. Il suffit de refaire l'étape 5.

## Comment c'est construit
- `MetreAR/` : le code de l'app en SwiftUI, RealityKit et ARKit.
- `MetreARTests/` : les tests des formules (aire, périmètre, profondeur, conversions).
- `project.yml` : la description du projet Xcode, générée avec XcodeGen.
- `.github/workflows/build.yml` : à chaque envoi de code, GitHub lance les tests dans le
  simulateur, compile l'app et produit `MetreAR.ipa`.

## Précision
- Vérifiez quelques mesures au ruban avant d'utiliser l'app pour commander des matériaux.
- Pour de meilleurs résultats : bonne lumière, mouvements lents, et des distances de moins
  d'une dizaine de mètres entre les points.
- L'aire est calculée à l'horizontale, comme sur un plan.
- Les poids des matériaux sont des moyennes, à confirmer avec le fournisseur.
