// Demo data: the user Anya with six posts and a PRO subscription. Safe to rerun.
import { PrismaClient } from "@prisma/client"

const db = new PrismaClient()
const day = 86_400_000
const now = Date.now()

const header = (text) => ({ type: "header", data: { text, level: 2 } })
const paragraph = (text) => ({ type: "paragraph", data: { text } })
const list = (items) => ({ type: "list", data: { style: "unordered", items } })

const posts = [
  {
    title: "Shipping the new billing flow",
    published: true,
    daysAgo: 2,
    blocks: [
      paragraph("We moved checkout to Stripe and the upgrade now takes one click."),
      header("What changed"),
      list([
        "PRO accounts get unlimited posts.",
        "The billing page shows the renewal date.",
        "The plan can be managed from the billing portal.",
      ]),
    ],
  },
  {
    title: "Server components in practice",
    published: true,
    daysAgo: 9,
    blocks: [
      paragraph("The dashboard reads posts on the server and streams the list."),
      header("Lessons"),
      paragraph("Keep data fetching next to the component that renders it."),
    ],
  },
  {
    title: "Writing with Editor.js",
    published: true,
    daysAgo: 16,
    blocks: [
      paragraph("Posts are stored as Editor.js blocks: headers, lists, code and tables."),
      { type: "code", data: { code: "const post = await db.post.findFirst()" } },
    ],
  },
  {
    title: "Draft: release notes for 0.3",
    published: false,
    daysAgo: 1,
    blocks: [
      header("Highlights"),
      list(["Demo mode with local mocks", "SQLite for local development"]),
    ],
  },
  {
    title: "Draft: dark mode polish",
    published: false,
    daysAgo: 4,
    blocks: [paragraph("Check contrast on cards, badges and the editor toolbar.")],
  },
  {
    title: "Draft: onboarding checklist",
    published: false,
    daysAgo: 6,
    blocks: [
      list(["Sign in", "Write a first post", "Upgrade to PRO", "Invite the team"]),
    ],
  },
]

const subscription = {
  stripeCustomerId: "cus_demo_anya",
  stripeSubscriptionId: "sub_demo_anya",
  stripePriceId: process.env.STRIPE_PRO_MONTHLY_PLAN_ID ?? "price_demo_pro_monthly",
  stripeCurrentPeriodEnd: new Date(now + 30 * day),
}

const user = await db.user.upsert({
  where: { email: "anya@taxonomy.dev" },
  update: subscription,
  create: {
    name: "Anya",
    email: "anya@taxonomy.dev",
    emailVerified: new Date(now),
    ...subscription,
  },
})

await db.post.deleteMany({ where: { authorId: user.id } })

for (const { title, published, daysAgo, blocks } of posts) {
  const date = new Date(now - daysAgo * day)
  await db.post.create({
    data: {
      title,
      published,
      content: JSON.stringify({ time: now, blocks, version: "2.26.5" }),
      createdAt: date,
      updatedAt: date,
      authorId: user.id,
    },
  })
}

console.log(`Seeded ${user.email} with ${posts.length} posts and a PRO plan.`)
await db.$disconnect()
