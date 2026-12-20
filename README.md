# Olist BI — Entrepôt de données et pilotage d'une place de marché

![PostgreSQL](https://img.shields.io/badge/PostgreSQL-17-336791?logo=postgresql&logoColor=white)
![Python](https://img.shields.io/badge/Python-3.12-3776AB?logo=python&logoColor=white)
![scikit--learn](https://img.shields.io/badge/scikit--learn-ML-F7931E?logo=scikitlearn&logoColor=white)
![Power BI](https://img.shields.io/badge/Power%20BI-Dashboard-F2C811?logo=powerbi&logoColor=black)

Chaîne décisionnelle complète construite sur environ 100 000 commandes réelles de la place de marché brésilienne **Olist** (2016-2018) : modélisation dimensionnelle, ETL avec contrôle qualité et traçabilité des rejets, analyses SQL avancées, tableau de bord de pilotage et modèle prédictif de l'insatisfaction client réintégré dans l'entrepôt.

> Projet réalisé dans le cadre du module *Sciences des Données, Big Data & IA* — ENSA Tétouan, 2026-2027.

---

## Questions métier

| Axe | Question de la direction |
|---|---|
| **Ventes** | Comment évoluent le chiffre d'affaires et le panier moyen, par catégorie et par région ? |
| **Livraison** | Les commandes arrivent-elles à temps ? Quelles régions sont mal desservies ? |
| **Satisfaction** | Les retards de livraison dégradent-ils les notes clients ? |
| **Vendeurs** | Quels vendeurs génèrent le plus de ventes, et lesquels présentent un risque ? |
| **Anticipation** | Peut-on identifier, dès la livraison, les commandes qui recevront une mauvaise note ? |

## Architecture

```mermaid
flowchart LR
    CSV["9 fichiers CSV<br/>(Kaggle)"] -->|chargement brut| SRC[("src")]
    SRC -->|typage · nettoyage · dédoublonnage| STG[("staging")]
    STG -->|clés de substitution · schéma en étoile| DW[("dw")]
    STG -.->|lignes invalides| REJ["dw.rejets"]
    DW --> SQL["Analyses SQL"]
    DW --> PBI["Tableau de bord<br/>Power BI"]
    DW --> ML["Modèles scikit-learn"]
    ML -->|scores| SCORE["dw.score_mecontentement"]
    SCORE --> PBI
```

Une base PostgreSQL organisée en trois couches :

| Schéma | Rôle |
|---|---|
| `src` | Copie fidèle des fichiers sources, sans transformation. Garantit la traçabilité et la rejouabilité. |
| `staging` | Typage, normalisation, traduction des catégories, résolution des doublons (avis multiples, paiements multiples). |
| `dw` | Entrepôt en étoile exploité par les analyses, le tableau de bord et le modèle prédictif. Contient aussi la table des rejets et les scores du modèle. |

## Données sources

[Brazilian E-Commerce Public Dataset by Olist](https://www.kaggle.com/datasets/olistbr/brazilian-ecommerce) — données réelles et anonymisées, issues de plusieurs systèmes opérationnels.

```mermaid
erDiagram
    CUSTOMERS ||--o{ ORDERS : "passe"
    ORDERS ||--o{ ORDER_ITEMS : "contient"
    ORDERS ||--o{ ORDER_PAYMENTS : "est réglée par"
    ORDERS ||--o{ ORDER_REVIEWS : "est évaluée par"
    PRODUCTS ||--o{ ORDER_ITEMS : "est commandé dans"
    SELLERS ||--o{ ORDER_ITEMS : "expédie"
    CATEGORY_TRANSLATION ||--o{ PRODUCTS : "traduit"
```

Points de qualité traités par l'ETL :

- un même client possède un identifiant par commande (`customer_id`) et un identifiant stable (`customer_unique_id`) ;
- une commande peut comporter plusieurs articles, plusieurs paiements et plusieurs avis ;
- dates de livraison absentes pour les commandes annulées ou non livrées ;
- catégories de produit manquantes ou sans traduction.

## Modèle dimensionnel

**Grain de la table de faits :** une ligne par article commandé.

| Table | Contenu |
|---|---|
| `fact_ventes` | Prix, frais de port, montant, délai de livraison, retard, indicateur de retard, note |
| `dim_date` | Dimension à rôles multiples : date d'achat, de livraison, de livraison estimée |
| `dim_client` | Client identifié par `customer_unique_id`, ville, État |
| `dim_vendeur` | Vendeur, ville, État |
| `dim_produit` | Catégorie (portugais et anglais), poids, dimensions |
| `dim_geographie` | État et grande région du Brésil, à rôles multiples : client et vendeur |
| `dim_statut` | Statut de la commande |

Le schéma détaillé et la justification des choix de conception sont disponibles dans [`design/`](design/).

## Stack technique

| Besoin | Outil |
|---|---|
| Stockage et transformation | PostgreSQL 17, SQL |
| Modélisation | draw.io |
| Restitution | Power BI Desktop |
| Apprentissage automatique | Python 3.12, pandas, scikit-learn |

## Structure du dépôt

```
olist-bi/
├── data/       fichiers sources (non versionnés)
├── sql/        creation.sql · etl.sql · analyse.sql
├── design/     schéma en étoile et justification
├── powerbi/    tableau de bord et captures
├── ml/         notebook du modèle et script d'écriture des scores
└── rapport/    rapport et support de soutenance
```

## Reproduire le projet

**Prérequis :** PostgreSQL 17, Python 3.12, Power BI Desktop.

1. Télécharger le [jeu de données](https://www.kaggle.com/datasets/olistbr/brazilian-ecommerce) et placer les fichiers CSV dans `data/`.
2. Installer les dépendances Python :
   ```bash
   pip install pandas scikit-learn sqlalchemy psycopg2-binary matplotlib jupyter
   ```
3. Créer la base, puis exécuter les scripts dans l'ordre, depuis la racine du dépôt :
   ```bash
   createdb -U postgres olist
   psql -U postgres -d olist -f sql/creation.sql
   psql -U postgres -d olist -f sql/etl.sql
   psql -U postgres -d olist -f sql/analyse.sql
   ```
4. Exécuter le notebook du dossier `ml/`, puis ouvrir le tableau de bord du dossier `powerbi/`.

## Avancement

- [x] Cadrage et architecture
- [ ] Conception de l'entrepôt (schéma en étoile, grain, typologie des mesures)
- [ ] Création et alimentation de l'entrepôt (ETL, contrôle qualité, rejets, réconciliation)
- [ ] Analyses SQL (fenêtrage, `ROLLUP`, classements)
- [ ] Tableau de bord Power BI et recommandations
- [ ] Modèle prédictif de l'insatisfaction et réintégration des scores

## Licence des données

Les données Olist sont publiées sous licence [CC BY-NC-SA 4.0](https://creativecommons.org/licenses/by-nc-sa/4.0/).
