# Données sources

Les fichiers CSV ne sont pas versionnés en raison de leur taille (121 Mo). Ils sont disponibles sur Kaggle : [Brazilian E-Commerce Public Dataset by Olist](https://www.kaggle.com/datasets/olistbr/brazilian-ecommerce).

Après téléchargement, placer les fichiers suivants dans ce dossier, sans les renommer :

| Fichier | Contenu | Lignes | Table chargée |
|---|---|---:|---|
| `olist_orders_dataset.csv` | Commandes : statut et dates | 99 441 | `src.orders` |
| `olist_order_items_dataset.csv` | Articles commandés : produit, vendeur, prix, port | 112 650 | `src.order_items` |
| `olist_order_payments_dataset.csv` | Paiements : mode, échéances, montant | 103 886 | `src.order_payments` |
| `olist_order_reviews_dataset.csv` | Avis clients : note et commentaire | 99 224 | `src.order_reviews` |
| `olist_customers_dataset.csv` | Clients : identifiants, ville, État | 99 441 | `src.customers` |
| `olist_sellers_dataset.csv` | Vendeurs : ville, État | 3 095 | `src.sellers` |
| `olist_products_dataset.csv` | Produits : catégorie, poids, dimensions | 32 951 | `src.products` |
| `product_category_name_translation.csv` | Traduction des catégories en anglais | 71 | `src.category_translation` |

Le fichier `olist_geolocation_dataset.csv`, également fourni, n'est pas utilisé.

Le chargement est assuré par [`sql/etl.sql`](../sql/etl.sql). Données publiées sous licence [CC BY-NC-SA 4.0](https://creativecommons.org/licenses/by-nc-sa/4.0/).
