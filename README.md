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
    CSV["8 fichiers CSV<br/>(Kaggle)"] -->|chargement brut| SRC[("src")]
    SRC -->|typage · valeurs vides| STG[("staging")]
    STG -->|contrôles · clés de substitution · étoile| DW[("dw")]
    STG -.->|lignes invalides| REJ["dw.etl_rejects"]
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
| `staging` | Données typées et valeurs vides normalisées, prêtes à alimenter l'entrepôt. Conserve aussi les paiements, au niveau commande. |
| `dw` | Entrepôt en étoile exploité par les analyses, le tableau de bord et le modèle prédictif. Contient aussi les rejets, l'audit de chargement, les contrôles qualité et les scores du modèle. |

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

Le fichier de géolocalisation fourni avec le jeu de données n'est pas utilisé.

### Contrôle qualité

| Défaut | Nombre | Règle de traitement |
|---|---:|---|
| Commandes sans date de livraison | 2 965 | Date et délais laissés à NULL |
| Produits sans catégorie | 610 | Catégorie `Unknown` |
| Produits dont la catégorie n'est pas traduite | 13 | Nom portugais conservé |
| Commandes avec plusieurs avis | 547 | Avis le plus récent conservé |
| Commandes dont le paiement diffère du total prix + port | 303 | Écart signalé, montants sources inchangés |

**Réconciliation :** 112 650 lignes lues = 112 650 chargées + 0 rejetée. Le CA de l'entrepôt (13 591 643,70 R$) est égal à la somme des prix du fichier source.

## Modèle dimensionnel

**Grain de la table de faits :** une ligne par article commandé.

| Table | Contenu |
|---|---|
| `fact_sales` | Prix, frais de port, délai de livraison, retard, note |
| `dim_date` | Dimension à rôles multiples : achat, livraison, livraison estimée, etc. |
| `dim_customer` | Client de la commande (`customer_id`), personne réelle (`customer_unique_id`) et adresse |
| `dim_seller` | Vendeur et adresse |
| `dim_product` | Catégorie (portugais et anglais), poids, dimensions |
| `dim_geography` | Code postal, ville et État, à rôles multiples : client et vendeur |
| `dim_order_status` | Statut de la commande |

![Schéma en étoile](design/schema_etoile.png)

Les choix de conception sont détaillés dans la [justification du schéma](design/justification.md).

## Prédire l'insatisfaction

Une forêt aléatoire estime, à la livraison, le risque qu'une commande reçoive une note de 1 ou 2. Les modèles sont entraînés sur les commandes passées jusqu'en avril 2018 et testés sur celles de mai à août 2018, de deux façons :

| Test | Modèle | Précision | Rappel | F1 |
|---|---|---:|---:|---:|
| **Toutes les commandes livrées** | Règle simple : retard = mécontent | 47 % | 20 % | 0,28 |
| | Arbre de décision | 31 % | 42 % | 0,35 |
| | Forêt aléatoire | 32 % | 41 % | 0,36 |
| **Clients encore contactables** | Règle simple : retard = mécontent | 15 % | 3 % | 0,05 |
| | Arbre de décision | 20 % | 34 % | 0,25 |
| | Forêt aléatoire (retenue) | 19 % | 35 % | 0,24 |

Le second test est plus difficile, mais plus utile. Il écarte les clients qui avaient déjà répondu à l'enquête avant de recevoir leur colis : leurs mauvaises notes sont faciles à prévoir, mais trop tard pour être évitées.

- **Le score sert à prioriser** : parmi les 5 % de clients les plus à risque, 31 % sont réellement mécontents, soit 3,7 fois plus qu'au hasard. Sur 4 411 commandes signalées, 3 858 sont encore contactables.
- **Plusieurs vendeurs, plus de risque** : 43 % de mécontents quand la commande est répartie entre plusieurs vendeurs, contre 8 % sinon.
- **En cas de retard, il faut agir avant la livraison** : 62 % de mécontents, contre 9 % à temps, et 70 % de ces commandes sont notées avant l'arrivée du colis. Le premier contact doit partir dès que la date promise est dépassée.
- **Une marge de progrès limitée** : d'autres algorithmes et des variables supplémentaires font passer le F1 de 0,24 à 0,26 au mieux. 71 % des mécontents ont commandé un seul article, livré à temps, et rien dans les données ne les signale clairement.

## Tableau de bord

Trois pages Power BI, de la vue d'ensemble à l'action. Fichier : [`olist_dashboard.pbix`](powerbi/olist_dashboard.pbix).

### Direction

Indicateurs clés comparés à des objectifs proposés par l'équipe projet, évolution du chiffre d'affaires et taux de retard par État. La période et les définitions sont affichées sur la page.

![Page Direction](powerbi/captures/direction.png)

### Opérations

Effet du retard sur la note et vendeurs à surveiller. La note moyenne passe de 4,29 pour une livraison à temps à 1,70 au-delà de 7 jours de retard.

![Page Opérations](powerbi/captures/operations.png)

### Clients à risque

Commandes signalées par le modèle prédictif, nombre de clients encore à contacter, et les 50 commandes au score le plus élevé parmi celles qui n'étaient pas notées à la livraison. La liste se filtre par État et par catégorie.

![Page Clients à risque](powerbi/captures/client_a_risque.png)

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
├── ml/         notebook du modèle, requête d'apprentissage et script d'écriture des scores
├── rapport/    rapport et support de soutenance
└── requirements.txt   dépendances Python
```

## Reproduire le projet

**Prérequis :** PostgreSQL 17, Python 3.12, Power BI Desktop.

1. Télécharger le [jeu de données](https://www.kaggle.com/datasets/olistbr/brazilian-ecommerce) et placer les fichiers CSV dans `data/`.
2. Installer les dépendances Python :
   ```bash
   pip install -r requirements.txt
   ```
3. Créer la base, puis exécuter les scripts dans l'ordre, depuis la racine du dépôt :
   ```bash
   createdb -U postgres -E UTF8 -T template0 olist
   psql -U postgres -d olist -f sql/creation.sql
   psql -U postgres -d olist -f sql/etl.sql
   psql -U postgres -d olist -f sql/analyse.sql
   ```
4. Calculer les scores de mécontentement et les écrire dans l'entrepôt :
   ```bash
   python ml/ecrire_scores.py
   ```
   L'analyse complète est dans [`ml/defi_mecontentement.ipynb`](ml/defi_mecontentement.ipynb).
5. Ouvrir [`powerbi/olist_dashboard.pbix`](powerbi/olist_dashboard.pbix) dans Power BI Desktop et actualiser les données. Si le message « A cyclic reference was encountered » s'affiche, relancer l'actualisation.

Le mot de passe PostgreSQL est demandé à l'exécution et n'est jamais enregistré. Pour une autre configuration, définir les variables d'environnement `PGHOST` (`localhost`), `PGPORT` (`5432`), `PGUSER` (`postgres`) et `PGDATABASE` (`olist`).

> `creation.sql` supprime et recrée le schéma `dw`, scores compris. Pour actualiser seulement les scores, relancer `ml/ecrire_scores.py`.

## Avancement

- [x] Cadrage et architecture
- [x] Conception de l'entrepôt (schéma en étoile, grain, typologie des mesures)
- [x] Création et alimentation de l'entrepôt (ETL, contrôle qualité, rejets, réconciliation)
- [x] Analyses SQL (fenêtrage, `ROLLUP`, classements)
- [x] Modèle prédictif de l'insatisfaction et réintégration des scores
- [x] Tableau de bord Power BI
- [ ] Recommandations et rapport

## Licence des données

Les données Olist sont publiées sous licence [CC BY-NC-SA 4.0](https://creativecommons.org/licenses/by-nc-sa/4.0/).
