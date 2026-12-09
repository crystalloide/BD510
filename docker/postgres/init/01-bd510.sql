-- BD510 - HL1 : table de comptes pour les transactions ACID et le MVCC
CREATE TABLE comptes (
  id        int PRIMARY KEY,
  titulaire text NOT NULL,
  solde     numeric(10,2) NOT NULL CHECK (solde >= 0)
);
INSERT INTO comptes VALUES (1, 'Alice', 100.00), (2, 'Bob', 50.00);
