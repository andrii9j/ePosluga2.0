import { z } from 'zod';
import { MEDIA_LIMITS } from './constants.js';

export const UA_PHONE_REGEX = /^\+380[0-9]{9}$/;
export const RNOKPP_REGEX = /^[0-9]{10}$/;
export const EDRPOU_REGEX = /^[0-9]{8}$/;
export const TELEGRAM_USERNAME_REGEX = /^[a-zA-Z0-9_]{5,32}$/;

/** Blocks common phishing / URL shortener links in chat messages (docs/05). */
export const FORBIDDEN_CHAT_LINK_REGEX =
  /(?:https?:\/\/)?(?:bit\.ly|tinyurl\.com|t\.co|cutt\.ly|rb\.gy|clck\.ru|olx-[a-z0-9-]+\.[a-z]+|novaposhta-[a-z0-9-]+\.[a-z]+)/i;

export const uaPhoneSchema = z
  .string()
  .trim()
  .regex(UA_PHONE_REGEX, 'Введіть коректний український номер у форматі +380XXXXXXXXX');

export const rnokppSchema = z
  .string()
  .trim()
  .regex(RNOKPP_REGEX, 'РНОКПП ФОП має містити рівно 10 цифр');

export const edrpouSchema = z
  .string()
  .trim()
  .regex(EDRPOU_REGEX, 'Код ЄДРПОУ компанії має містити рівно 8 цифр');

export const serviceModeSchema = z.enum(['at_client', 'at_specialist', 'online']);
export const pricingTypeSchema = z.enum(['fixed', 'hourly', 'negotiable']);
export const specialistTypeSchema = z.enum(['individual', 'fop', 'company']);

export const createTenderSchema = z
  .object({
    categoryId: z.number().int().positive(),
    title: z.string().trim().min(5, 'Мінімум 5 символів').max(120, 'Максимум 120 символів'),
    description: z.string().trim().max(2000).optional(),
    serviceMode: serviceModeSchema,
    settlementId: z.number().int().positive(),
    districtName: z.string().trim().max(120).optional(),
    budgetFrom: z.number().int().nonnegative().nullable().optional(),
    budgetTo: z.number().int().nonnegative().nullable().optional(),
    pricingType: pricingTypeSchema.default('negotiable'),
    contactPhone: uaPhoneSchema,
    exactAddress: z.string().trim().max(250).optional(),
    apartmentDetails: z.string().trim().max(120).optional(),
    accessNotes: z.string().trim().max(500).optional(),
    photoPaths: z
      .array(z.string().min(1))
      .max(MEDIA_LIMITS.MAX_INITIAL_ORDER_PHOTOS, 'Максимум 3 фото при створенні заявки')
      .default([]),
  })
  .refine(
    (d) => d.budgetFrom == null || d.budgetTo == null || d.budgetTo >= d.budgetFrom,
    { message: 'Бюджет «до» не може бути меншим за бюджет «від»', path: ['budgetTo'] },
  );

export const submitProposalSchema = z.object({
  orderId: z.string().uuid(),
  priceAmount: z.number().int().nonnegative().nullable(),
  pricingType: pricingTypeSchema.default('fixed'),
  estimatedDuration: z.string().trim().max(80).optional(),
  message: z.string().trim().min(10, 'Мінімум 10 символів').max(1500, 'Максимум 1500 символів'),
});

export const submitReviewSchema = z.object({
  orderId: z.string().uuid(),
  ratingOverall: z.number().int().min(1).max(5),
  ratingQuality: z.number().int().min(1).max(5).nullable().optional(),
  ratingPunctuality: z.number().int().min(1).max(5).nullable().optional(),
  ratingPrice: z.number().int().min(1).max(5).nullable().optional(),
  comment: z.string().trim().max(1000).optional(),
  photoPaths: z
    .array(z.string().min(1))
    .max(MEDIA_LIMITS.MAX_REVIEW_PHOTOS, 'Максимум 3 фото у відгуку')
    .default([]),
});

export const chatMessageSchema = z
  .object({
    conversationId: z.string().uuid(),
    body: z.string().trim().max(2000, 'Максимум 2000 символів').nullable().optional(),
    attachmentPath: z.string().min(1).nullable().optional(),
  })
  .refine(
    (d) => (d.body != null && d.body.length > 0) || d.attachmentPath != null,
    { message: 'Повідомлення не може бути порожнім' },
  )
  .refine(
    (d) => !d.body || !FORBIDDEN_CHAT_LINK_REGEX.test(d.body),
    { message: 'Повідомлення містить заборонене посилання', path: ['body'] },
  );

export const kycSubmissionSchema = z.discriminatedUnion('specialistType', [
  z.object({
    specialistType: z.literal('individual'),
    documentType: z.enum(['id_card', 'passport_book', 'driver_license']),
    consentAccepted: z.literal(true),
  }),
  z.object({
    specialistType: z.literal('fop'),
    taxIdPrivate: rnokppSchema,
    documentType: z.enum(['id_card', 'passport_book', 'driver_license']),
    consentAccepted: z.literal(true),
  }),
  z.object({
    specialistType: z.literal('company'),
    taxIdPrivate: edrpouSchema,
    businessName: z.string().trim().min(2).max(160),
    documentType: z.enum(['id_card', 'passport_book', 'driver_license']),
    consentAccepted: z.literal(true),
  }),
]);
