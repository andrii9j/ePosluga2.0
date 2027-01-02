import { describe, expect, it } from 'vitest';
import {
  canTransitionOrder,
  chatMessageSchema,
  computeBayesianRating,
  createTenderSchema,
  edrpouSchema,
  kycSubmissionSchema,
  rnokppSchema,
  submitProposalSchema,
  submitReviewSchema,
  uaPhoneSchema,
} from '../index.js';

describe('@eposluga/shared domain validation & invariants', () => {
  it('validates Ukrainian +380 phone numbers strictly', () => {
    expect(uaPhoneSchema.safeParse('+380671234567').success).toBe(true);
    expect(uaPhoneSchema.safeParse('+48501234567').success).toBe(false);
    expect(uaPhoneSchema.safeParse('0671234567').success).toBe(false);
    expect(uaPhoneSchema.safeParse('+38067123456').success).toBe(false);
  });

  it('distinguishes FOP RNOKPP (10 digits) from Company EDRPOU (8 digits)', () => {
    expect(rnokppSchema.safeParse('3145609821').success).toBe(true);
    expect(rnokppSchema.safeParse('43219876').success).toBe(false);
    expect(edrpouSchema.safeParse('43219876').success).toBe(true);
    expect(edrpouSchema.safeParse('3145609821').success).toBe(false);

    expect(
      kycSubmissionSchema.safeParse({
        specialistType: 'fop',
        taxIdPrivate: '3145609821',
        documentType: 'id_card',
        consentAccepted: true,
      }).success,
    ).toBe(true);

    expect(
      kycSubmissionSchema.safeParse({
        specialistType: 'company',
        taxIdPrivate: '43219876',
        businessName: 'ТОВ «Чистий Дім»',
        documentType: 'id_card',
        consentAccepted: true,
      }).success,
    ).toBe(true);
  });

  it('enforces max 3 initial photos and valid budget range on tender creation', () => {
    const base = {
      categoryId: 2,
      title: 'Заміна змішувача на кухні',
      serviceMode: 'at_client' as const,
      settlementId: 1,
      contactPhone: '+380671234567',
      budgetFrom: 800,
      budgetTo: 1400,
      photoPaths: ['a.webp', 'b.webp', 'c.webp'],
    };
    expect(createTenderSchema.safeParse(base).success).toBe(true);
    expect(
      createTenderSchema.safeParse({ ...base, photoPaths: ['1', '2', '3', '4'] }).success,
    ).toBe(false);
    expect(
      createTenderSchema.safeParse({ ...base, budgetFrom: 2000, budgetTo: 1000 }).success,
    ).toBe(false);
  });

  it('blocks empty chat messages and phishing short links', () => {
    const convId = '11111111-2222-3333-4444-555555555555';
    expect(chatMessageSchema.safeParse({ conversationId: convId, body: 'Добрий день!' }).success).toBe(true);
    expect(chatMessageSchema.safeParse({ conversationId: convId, body: '   ' }).success).toBe(false);
    expect(
      chatMessageSchema.safeParse({
        conversationId: convId,
        body: 'Оплатіть за посиланням bit.ly/scam123',
      }).success,
    ).toBe(false);
  });

  it('computes Bayesian weighted rating with 1.0 verified vs 0.35 soft review weights', () => {
    const verifiedOnly = computeBayesianRating([{ ratingOverall: 1, isVerifiedOrder: true }]);
    const softOnly = computeBayesianRating([{ ratingOverall: 1, isVerifiedOrder: false }]);
    expect(softOnly).toBeGreaterThan(verifiedOnly);
    expect(computeBayesianRating([])).toBe(0);
  });

  it('enforces separate state machines for tender, direct, and direct_followup', () => {
    expect(canTransitionOrder('tender', 'open', 'assigned')).toBe(true);
    expect(canTransitionOrder('tender', 'open', 'rescheduled')).toBe(false);
    expect(canTransitionOrder('direct', 'requested', 'rescheduled')).toBe(true);
    expect(canTransitionOrder('direct_followup', 'pending_confirmation', 'confirmed')).toBe(true);
    expect(canTransitionOrder('direct_followup', 'rejected', 'confirmed')).toBe(false);
  });

  it('validates proposals and reviews constraints', () => {
    const orderId = '11111111-2222-3333-4444-555555555555';
    expect(
      submitProposalSchema.safeParse({
        orderId,
        priceAmount: 950,
        pricingType: 'fixed',
        message: 'Досвід 8 років, виконаю роботу завтра о 10:00.',
      }).success,
    ).toBe(true);
    expect(
      submitReviewSchema.safeParse({
        orderId,
        ratingOverall: 5,
        photoPaths: ['a.webp', 'b.webp', 'c.webp', 'd.webp'],
      }).success,
    ).toBe(false);
  });
});
