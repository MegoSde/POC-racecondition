# POC-racecondition

Small proof-of-concept demonstrating **race conditions** and different strategies to prevent them.

All architectures use the **same database** and **same frontend** — only the backend logic changes.

Your job:
👉 Break it.

---

## 🚀 Start the project

```bash
docker compose up -d --build
```

Open:

```
https://localhost:8443
```

Accept the certificate warning (development certificate).

---

## 🧠 What you are testing

The system simulates a **restaurant table reservation system**.

Several backend architectures exist — each attempts to prevent double booking in a different way.

| ID          | Architecture                 | Idea                                |
| ----------- | ---------------------------- | ----------------------------------- |
| naive       | DB BLL, no constraints       | Completely unsafe                   |
| strict      | DB constraint + transaction  | Database handles consistency        |
| apibll-notx | API logic, no transaction    | Looks correct but breaks under load |
| singleton   | API mutex                    | Works only on a single instance     |
| load        | Multiple singleton instances | Fails in distributed systems        |

All of them share the same UI — only the API endpoint changes.

---

## 🧪 Race condition test (Burp Suite)

We will intentionally send **many identical reservation requests at the same time**.

### Steps

1. Open the site
2. Make a reservation normally once
3. Capture the request in **Burp Suite Proxy**
4. Send it to **Repeater**

Now:

➡️ Press **Send 10–15 times use send group in parallel)

Expected:
Some architectures will create **more reservations than tables**.

---

## 🔍 Verify database corruption

After testing, run the sanity check SQL:

```
/db/sanitycheck.sql
```

(You can rename the reservation name first to easily find your own rows.)

You may observe:

* More reservations than available tables
* Reservations without table assignments
* Duplicate bookings
* Other inconsistent data

---

## 🎯 Goal

Understand:

* Why race conditions happen
* Why "it worked in testing" is meaningless
* Why transactions, constraints and distributed systems matter
* Why mutex ≠ safe in multi-instance environments

---

Have fun breaking it 🙂
