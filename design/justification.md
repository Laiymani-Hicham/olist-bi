# Justification du schéma en étoile

![Schéma en étoile](schema_etoile.png)

**Processus et grain.** Le processus modélisé est la vente. *Une ligne de `fact_sales` représente un article d'une commande, identifié par (`order_id`, `order_item_id`).* Une ligne par commande serait plus simple pour la livraison et la satisfaction, mais 9 803 commandes contiennent plusieurs articles et 1 278 plusieurs vendeurs : le CA par catégorie et par vendeur ne serait plus calculable. Le grain article conserve ce détail et permet de revenir à la commande par regroupement.

**Conséquence.** Le délai, le retard et la note appartiennent à la commande et sont répétés sur chaque article. Ils sont donc ramenés à une valeur par commande avant tout calcul. Sans cette précaution, la note moyenne serait de 4,03 au lieu de 4,10.

**Dates.** Une seule dimension `dim_date` joue plusieurs rôles grâce à des clés étrangères distinctes (achat, livraison, date estimée, etc.). La clé reste NULL si l'événement n'a pas eu lieu.

**Client et géographie.** `dim_customer` contient une ligne par `customer_unique_id`, car `customer_id` change à chaque commande (99 441 identifiants pour 96 096 clients). La géographie est reliée directement aux faits, avec un rôle client et un rôle vendeur : l'étoile reste pure et chaque vente conserve l'adresse du moment, même si le client déménage.

**Paiements.** Ils sont exclus des faits : une commande peut avoir plusieurs paiements, qu'aucune règle ne permet de répartir entre ses articles. Ils restent disponibles dans `staging`.

## Annexe 1 : indicateurs et axes d'analyse

| Question | Indicateurs | Axes |
|---|---|---|
| Ventes | CA, nombre de commandes, panier moyen | mois, catégorie, État et région du client |
| Livraison | délai moyen, taux de retard | État et région du client |
| Satisfaction | note moyenne | à temps ou en retard, tranche de retard |
| Vendeurs | CA, nombre de commandes, note moyenne | vendeur, État du vendeur |

## Annexe 2 : type des mesures

| Mesure | Type | Agrégation correcte |
|---|---|---|
| `price`, `freight_value` | Additive | Somme sur tous les axes |
| `delivery_delay_days`, `delay_days` | Non additive | Moyenne, une valeur par commande |
| `review_score` | Non additive | Moyenne, une valeur par commande |
| Panier moyen, taux de retard | Non additive (calculée) | Rapport de deux sommes |

Aucune mesure n'est semi-additive : le modèle ne contient ni stock ni solde.
