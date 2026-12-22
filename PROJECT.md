# מבצעים רמי לוי

אפליקציה שמציגה רק את המבצעים הטובים באמת ברמי לוי, עם רשימת קניות חכמה, למשפחה.

```yaml
audience: family          # personal | family | public | commercial
platform: android         # android | web | worker | hardware | tool
size: M                   # S | M | L
merge_mode: main          # chosen 2026-12-19 for night-shift (safety net always: schema, auth, payments, deleting data, prod config)
stage: build              # idea | spike | skeleton | build | launched | frozen
review_date: 2027-01-20   # check usage on this date
usage_counter: false      # suggested: true (family app) - needs the shared counter worker first
repo: public              # releases must be public for the in-app updater
backup: true              # settings/list export + restore exists
mcp_tools: true           # rami_search, rami_best_deals, rami_categories, rami_stores in yonatan-mcp
```

## משתמשים ומכשירים
יונתן והמשפחה, טלפוני Android. שימוש בעיקר לפני קנייה ובתוך הסופר (מצב סופר, סורק).

## משימות מרכזיות
1. לראות מה באמת במבצע השבוע בסניף שלי
2. לבנות רשימת קניות ולדעת כמה תעלה ומה במבצע
3. בסופר: לסרוק ולסמן, להציג כרטיס מועדון בקופה
4. לעקוב אחרי מוצרים ולקבל התראה כשהם במבצע

## נתונים
קבצי שקיפות המחירים שרמי לוי חייבת לפרסם לפי חוק (פורטל Cerberus, FTPS). צינור Python ב־GitHub Actions כל 3 שעות → JSON ב־GitHub Pages. מותר: חוק שקיפות מחירים. yonatan-mcp קורא את אותו JSON (שינויים מוסיפים בלבד).

## מחוץ לתחום
- רשתות אחרות (בעתיד, מתאם לכל רשת)
- חשבונות משתמש

## ההנחה המסוכנת
אפשר להוריד ולפענח את קבצי הפורטל באופן אמין · spike: `stage0/` הצליח, הצינור רץ יומית מאז.

## הצלחה
המשפחה פותחת את האפליקציה לפני כל קנייה ומשתמשת ברשימה ובמצב סופר.

## תוכנית
**עיצוב רגוע, "שלושה מקומות"** (אושר 22.12, פירוט ב־`DESIGN.md` ובדוח `docs/rethink/2026-12-22-design.md`). כל השלבים נבנו ב־22.12, ומחכים לניסיון בקנייה אמיתית:
1. (נבנה 22.12, `2d83e26`, מחכה לניסיון) שורות הרשימה והפס למטה, וניסיון בקנייה אחת אמיתית. נכשל אם חסר מידע בשורה או אם צריך לפתוח מוצרים שוב ושוב כדי לשנות כמות.
2. מסך המבצעים: שורות קצרות, סינון אחד, קטגוריות כטקסט.
3. פתיחה ברשימה ושלוש לשוניות.
4. התאמת מה שנוסף במשמרת הלילה של 22.12 לכלל נגד עומס.

ראה `SPEC.md` (שלבים 1-4 בוצעו ברובם). רשימה משותפת: Firebase מוגדר (`OPERATIONS.md`), נשאר לבדוק עם שני טלפונים.
