# Visionneuse Spec

La Visionneuse Spec est l’endroit où l’on ouvre, regarde et mesure des spectres : un spectre extrait
de HST ou de JWST, un produit ESPaDOnS, une image à une dimension, ou une table que vous avez écrite
vous-même. Elle fonctionne sans connexion. Ouvrez-la depuis sa tuile de l’accueil, ou par
**Aller ▸ Visionneuse Spec** (⌘9).

Ce chapitre grandit avec Verbinal 1.4.3 : le graphique, les unités, les raies, les marques et les
mesures viennent ensuite.

## Ouvrir un spectre

- **Ouvrir un spectre…** dans la visionneuse vide, ou déposez-y un fichier.
- Avec des spectres ouverts, **Ouvrir un spectre…** sous la liste en ajoute un autre.
- Depuis la [Visionneuse FITS](04-fits-viewer.md) : une table qui contient un spectre a
  **Ouvrir dans la Visionneuse Spec**.
- Depuis la [Visionneuse Cube](05-cube-viewer.md) : **Envoyer à la Visionneuse Spec**, dans la sonde de
  spectre, envoie le spectre du pixel sondé, sur l’axe spectral du cube. Un axe de vitesse est affiché
  en fréquences, d’après la fréquence de repos du cube, et la Visionneuse Spec le dit.
- Elle lit :
  - les tables FITS, comme un `_x1d` de HST, un `x1d` de JWST ou un spectre SDSS ;
  - les images dont les rangées sont un spectre, comme les produits ESPaDOnS du CFHT ;
  - les images à une dimension avec un axe de longueur d’onde ;
  - les tables CSV et ECSV.

Un fichier qui ne contient aucun spectre le dit, et rien d’autre ne change.

## Les sources

Chaque fichier ouvert est une source dans la liste de gauche ; celle qui est sélectionnée est
affichée. **Fermer**, dans le menu d’une source, la ferme.

Certains fichiers contiennent plus d’un spectre. Un produit ESPaDOnS en contient quatre : normalisé
ou non, chacun avec ou sans la correction automatique des longueurs d’onde. **Spectre** choisit celui
qui est affiché.

## Ce qui a été lu

À côté de la liste, la Visionneuse Spec dit ce qu’elle a lu, et comment :

- **Lu comme** : le genre de fichier, et les colonnes ou rangées qu’elle a prises.
- **Points** et **Plage** : la taille du spectre, dans sa propre unité.
- **Flux** et **Incertitude** : l’unité du flux, comme le fichier l’écrit, et si le fichier donne
  une incertitude.
- **Longueurs d’onde** : dans l’air, dans le vide, ou non précisé.
- **Déjà corrigé** : une correction de vitesse que la chaîne de traitement du fichier a déjà
  appliquée, comme la correction héliocentrique d’un produit ESPaDOnS. Une vitesse radiale mesurée
  dessus ne doit pas être corrigée une seconde fois.
- **Supposé, car le fichier ne le dit pas** : chaque unité ou fait que le fichier omet, et ce que la
  Visionneuse Spec a pris à sa place. Un produit ESPaDOnS, par exemple, écrit ses longueurs d’onde en
  nm sans le dire.

## Le graphique

Le spectre sélectionné est tracé en pleine résolution à tout zoom : une raie étroite n’est jamais
moyennée au point de disparaître. Les ordres échelle alternent en bleu et en orange, de sorte que là
où ils se recouvrent, vous voyez les deux. Le curseur lit la longueur d’onde et le flux sous lui, et,
quand le fichier donne une incertitude, σ et le S/B.

- Faites défiler, ⌘-défilez ou pincez pour zoomer autour du pointeur ; balayez ou faites glisser pour
  vous déplacer le long du spectre.
- ⌥-défiler zoome le flux ; **Flux automatique** rend la plage à ce qui est affiché.
- ⌘-glisser sélectionne une bande ; **Effacer la bande**, ou Échap, l’efface.
- Double-cliquez sur le graphique, ou **Ajuster**, pour afficher tout le spectre.
- La bande sous le graphique est le spectre entier, avec ce qui est affiché encadré : faites-la glisser
  ou cliquez dessus pour déplacer la vue.

Au-dessus du graphique, le menu **Unité spectrale** affiche l’axe en Å, nm, µm, cm⁻¹, GHz, MHz ou keV,
et le menu **Unité de flux** affiche le flux dans toute unité vers laquelle il se convertit, comme le Jy
ou les magnitudes AB. Le choix d’une unité ne change que ce que vous voyez : les mesures se font sur les
données dans leurs propres unités. **±1σ** affiche ou masque la bande de l’incertitude du fichier.

## Les marques

Les marques nomment ce que vous trouvez sur un spectre : une raie, ou une bande sur une partie de
celui-ci, comme la fenêtre d’une raie ou du continu. Elles sont gardées avec le fichier, en longueurs
d’onde, de sorte qu’elles restent sur leur détail dans toute unité où vous affichez le spectre.

- ⌘-glissez une bande, puis **Marquer la bande**.
- Cliquez avec le bouton droit sur le graphique, puis **Marquer une raie ici**.
- La liste **Marques** à côté du graphique nomme chaque marque et l’endroit où elle se trouve. Tapez le
  libellé d’une marque et appuyez sur Retour pour le garder ; cliquez sur une marque pour centrer la vue
  dessus ; sa corbeille la supprime. Cliquez avec le bouton droit sur une marque du graphique pour la
  retirer.

Vos marques sont vermillon, celles d’un assistant vert bleuté.
