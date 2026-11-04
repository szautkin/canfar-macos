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
