import { PrismaClient } from '@prisma/client';

const prisma = new PrismaClient();

async function main() {
  console.log('🌱 Seeding database...');

  // Seed venues
  const venues = [
    {
      name: 'Grey Lady',
      address: '77 Delancey St',
      city: 'New York',
      state: 'NY',
      latitude: 40.7184,
      longitude: -73.9888,
    },
    {
      name: 'Brass Monkey',
      address: '55 Little W 12th St',
      city: 'New York',
      state: 'NY',
      latitude: 40.7401,
      longitude: -74.0065,
    },
    {
      name: 'Phebes',
      address: '359 Bowery',
      city: 'New York',
      state: 'NY',
      latitude: 40.7265,
      longitude: -73.9923,
    },
    {
      name: 'Kind Regards',
      address: '40 Ave B',
      city: 'New York',
      state: 'NY',
      latitude: 40.7245,
      longitude: -73.9815,
    },
  ];

  for (const venue of venues) {
    await prisma.venue.upsert({
      where: { name: venue.name },
      update: {},
      create: venue,
    });
  }

  console.log('✅ Seeded 4 venues');
  console.log('🎉 Database seeded successfully!');
}

main()
  .catch((e) => {
    console.error('❌ Error seeding database:', e);
    process.exit(1);
  })
  .finally(async () => {
    await prisma.$disconnect();
  });
