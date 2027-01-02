
export type Json = string | number | boolean | null | { [key: string]: Json | undefined } | Json[]

export type Database = {
  
  "graphql_public": {
          Tables: {
            [_ in never]: never
          }
          Views: {
            [_ in never]: never
          }
          Functions: {
            "graphql":
{ Args: { "extensions"?: Json,"operationName"?: string,"query"?: string,"variables"?: Json }; Returns: Json
                           }
          }
          Enums: {
            [_ in never]: never
          }
          CompositeTypes: {
            [_ in never]: never
          }
        },"public": {
          Tables: {
            "admin_audit_logs": {
                  Row: {
                    "action": string,"actor_id": string,"created_at": string,"details": NonNullable<Json>,"id": number,"ip_address": unknown,"target_id": string,"target_type": string
                  }
                  ComputedFields: never
                  Insert: {
                    "action": string,"actor_id": string,"created_at"?: string,"details"?: NonNullable<Json>,"id"?: number,"ip_address"?: unknown,"target_id": string,"target_type": string
                  }
                  Update: {
                    "action"?: string,"actor_id"?: string,"created_at"?: string,"details"?: NonNullable<Json>,"id"?: number,"ip_address"?: unknown,"target_id"?: string,"target_type"?: string
                  }
                  Relationships: [
                    
                  ]
                },"admin_roles": {
                  Row: {
                    "created_at": string,"granted_by": string | null,"revoked_at": string | null,"role": Database["public"]['Enums']["admin_role"],"user_id": string
                  }
                  ComputedFields: never
                  Insert: {
                    "created_at"?: string,"granted_by"?: string | null,"revoked_at"?: string | null,"role": Database["public"]['Enums']["admin_role"],"user_id": string
                  }
                  Update: {
                    "created_at"?: string,"granted_by"?: string | null,"revoked_at"?: string | null,"role"?: Database["public"]['Enums']["admin_role"],"user_id"?: string
                  }
                  Relationships: [
                    
                  ]
                },"blocked_users": {
                  Row: {
                    "blocked_id": string,"blocker_id": string,"created_at": string
                  }
                  ComputedFields: never
                  Insert: {
                    "blocked_id": string,"blocker_id": string,"created_at"?: string
                  }
                  Update: {
                    "blocked_id"?: string,"blocker_id"?: string,"created_at"?: string
                  }
                  Relationships: [
                    {
      foreignKeyName: "blocked_users_blocked_id_fkey"
      columns: ["blocked_id"]
isOneToOne: false
      referencedRelation: "profiles"
      referencedColumns: ["id"]
    },{
      foreignKeyName: "blocked_users_blocker_id_fkey"
      columns: ["blocker_id"]
isOneToOne: false
      referencedRelation: "profiles"
      referencedColumns: ["id"]
    }
                  ]
                },"categories": {
                  Row: {
                    "allowed_service_modes": (Database["public"]['Enums']["service_mode"])[],"default_pricing_type": Database["public"]['Enums']["pricing_type"],"icon": string,"id": number,"is_active": boolean,"name_uk": string,"parent_id": number | null,"slug": string,"sort_order": number
                  }
                  ComputedFields: never
                  Insert: {
                    "allowed_service_modes"?: (Database["public"]['Enums']["service_mode"])[],"default_pricing_type"?: Database["public"]['Enums']["pricing_type"],"icon": string,"id"?: number,"is_active"?: boolean,"name_uk": string,"parent_id"?: number | null,"slug": string,"sort_order"?: number
                  }
                  Update: {
                    "allowed_service_modes"?: (Database["public"]['Enums']["service_mode"])[],"default_pricing_type"?: Database["public"]['Enums']["pricing_type"],"icon"?: string,"id"?: number,"is_active"?: boolean,"name_uk"?: string,"parent_id"?: number | null,"slug"?: string,"sort_order"?: number
                  }
                  Relationships: [
                    {
      foreignKeyName: "categories_parent_id_fkey"
      columns: ["parent_id"]
isOneToOne: false
      referencedRelation: "categories"
      referencedColumns: ["id"]
    }
                  ]
                },"contact_reveals": {
                  Row: {
                    "channel": Database["public"]['Enums']["contact_channel"],"client_id": string,"created_at": string,"followup_dismissed_at": string | null,"followup_sent_at": string | null,"id": string,"specialist_id": string
                  }
                  ComputedFields: never
                  Insert: {
                    "channel"?: Database["public"]['Enums']["contact_channel"],"client_id": string,"created_at"?: string,"followup_dismissed_at"?: string | null,"followup_sent_at"?: string | null,"id"?: string,"specialist_id": string
                  }
                  Update: {
                    "channel"?: Database["public"]['Enums']["contact_channel"],"client_id"?: string,"created_at"?: string,"followup_dismissed_at"?: string | null,"followup_sent_at"?: string | null,"id"?: string,"specialist_id"?: string
                  }
                  Relationships: [
                    {
      foreignKeyName: "contact_reveals_client_id_fkey"
      columns: ["client_id"]
isOneToOne: false
      referencedRelation: "profiles"
      referencedColumns: ["id"]
    },{
      foreignKeyName: "contact_reveals_specialist_id_fkey"
      columns: ["specialist_id"]
isOneToOne: false
      referencedRelation: "specialist_profiles"
      referencedColumns: ["user_id"]
    }
                  ]
                },"conversations": {
                  Row: {
                    "client_id": string,"closed_reason": string | null,"created_at": string,"id": string,"is_read_only": boolean,"last_message_at": string | null,"last_message_preview": string | null,"order_id": string,"specialist_id": string
                  }
                  ComputedFields: never
                  Insert: {
                    "client_id": string,"closed_reason"?: string | null,"created_at"?: string,"id"?: string,"is_read_only"?: boolean,"last_message_at"?: string | null,"last_message_preview"?: string | null,"order_id": string,"specialist_id": string
                  }
                  Update: {
                    "client_id"?: string,"closed_reason"?: string | null,"created_at"?: string,"id"?: string,"is_read_only"?: boolean,"last_message_at"?: string | null,"last_message_preview"?: string | null,"order_id"?: string,"specialist_id"?: string
                  }
                  Relationships: [
                    {
      foreignKeyName: "conversations_client_id_fkey"
      columns: ["client_id"]
isOneToOne: false
      referencedRelation: "profiles"
      referencedColumns: ["id"]
    },{
      foreignKeyName: "conversations_order_id_fkey"
      columns: ["order_id"]
isOneToOne: true
      referencedRelation: "orders"
      referencedColumns: ["id"]
    },{
      foreignKeyName: "conversations_specialist_id_fkey"
      columns: ["specialist_id"]
isOneToOne: false
      referencedRelation: "profiles"
      referencedColumns: ["id"]
    }
                  ]
                },"data_export_jobs": {
                  Row: {
                    "completed_at": string | null,"created_at": string,"error_message": string | null,"expires_at": string | null,"file_path": string | null,"id": string,"record_count": number,"status": Database["public"]['Enums']["export_job_status"],"user_id": string
                  }
                  ComputedFields: never
                  Insert: {
                    "completed_at"?: string | null,"created_at"?: string,"error_message"?: string | null,"expires_at"?: string | null,"file_path"?: string | null,"id"?: string,"record_count"?: number,"status"?: Database["public"]['Enums']["export_job_status"],"user_id": string
                  }
                  Update: {
                    "completed_at"?: string | null,"created_at"?: string,"error_message"?: string | null,"expires_at"?: string | null,"file_path"?: string | null,"id"?: string,"record_count"?: number,"status"?: Database["public"]['Enums']["export_job_status"],"user_id"?: string
                  }
                  Relationships: [
                    {
      foreignKeyName: "data_export_jobs_user_id_fkey"
      columns: ["user_id"]
isOneToOne: false
      referencedRelation: "profiles"
      referencedColumns: ["id"]
    }
                  ]
                },"deleted_phone_cooldowns": {
                  Row: {
                    "blocked_until": string,"created_at": string,"phone_hash": string
                  }
                  ComputedFields: never
                  Insert: {
                    "blocked_until": string,"created_at"?: string,"phone_hash": string
                  }
                  Update: {
                    "blocked_until"?: string,"created_at"?: string,"phone_hash"?: string
                  }
                  Relationships: [
                    
                  ]
                },"escrow_payments": {
                  Row: {
                    "amount_kopiyky": number,"created_at": string,"held_at": string | null,"id": string,"order_id": string,"platform_fee_kopiyky": number,"provider": string,"provider_payment_id": string,"refunded_at": string | null,"released_at": string | null,"status": string
                  }
                  ComputedFields: never
                  Insert: {
                    "amount_kopiyky": number,"created_at"?: string,"held_at"?: string | null,"id"?: string,"order_id": string,"platform_fee_kopiyky"?: number,"provider": string,"provider_payment_id": string,"refunded_at"?: string | null,"released_at"?: string | null,"status": string
                  }
                  Update: {
                    "amount_kopiyky"?: number,"created_at"?: string,"held_at"?: string | null,"id"?: string,"order_id"?: string,"platform_fee_kopiyky"?: number,"provider"?: string,"provider_payment_id"?: string,"refunded_at"?: string | null,"released_at"?: string | null,"status"?: string
                  }
                  Relationships: [
                    {
      foreignKeyName: "escrow_payments_order_id_fkey"
      columns: ["order_id"]
isOneToOne: true
      referencedRelation: "orders"
      referencedColumns: ["id"]
    }
                  ]
                },"favorites": {
                  Row: {
                    "client_id": string,"created_at": string,"specialist_id": string
                  }
                  ComputedFields: never
                  Insert: {
                    "client_id": string,"created_at"?: string,"specialist_id": string
                  }
                  Update: {
                    "client_id"?: string,"created_at"?: string,"specialist_id"?: string
                  }
                  Relationships: [
                    {
      foreignKeyName: "favorites_client_id_fkey"
      columns: ["client_id"]
isOneToOne: false
      referencedRelation: "profiles"
      referencedColumns: ["id"]
    },{
      foreignKeyName: "favorites_specialist_id_fkey"
      columns: ["specialist_id"]
isOneToOne: false
      referencedRelation: "specialist_profiles"
      referencedColumns: ["user_id"]
    }
                  ]
                },"feature_flags": {
                  Row: {
                    "description": string,"enabled": boolean,"key": string,"rollout_meta": NonNullable<Json>,"updated_at": string,"updated_by": string | null
                  }
                  ComputedFields: never
                  Insert: {
                    "description": string,"enabled"?: boolean,"key": string,"rollout_meta"?: NonNullable<Json>,"updated_at"?: string,"updated_by"?: string | null
                  }
                  Update: {
                    "description"?: string,"enabled"?: boolean,"key"?: string,"rollout_meta"?: NonNullable<Json>,"updated_at"?: string,"updated_by"?: string | null
                  }
                  Relationships: [
                    
                  ]
                },"geocoding_cache": {
                  Row: {
                    "address_text_hash": string,"cached_at": string,"expires_at": string,"formatted_address": string,"lat": number | null,"lng": number | null,"place_id": string,"query_text": string
                  }
                  ComputedFields: never
                  Insert: {
                    "address_text_hash": string,"cached_at"?: string,"expires_at"?: string,"formatted_address": string,"lat"?: number | null,"lng"?: number | null,"place_id": string,"query_text": string
                  }
                  Update: {
                    "address_text_hash"?: string,"cached_at"?: string,"expires_at"?: string,"formatted_address"?: string,"lat"?: number | null,"lng"?: number | null,"place_id"?: string,"query_text"?: string
                  }
                  Relationships: [
                    
                  ]
                },"messages": {
                  Row: {
                    "attachment_path": string | null,"body": string | null,"conversation_id": string,"created_at": string,"id": string,"read_at": string | null,"sender_display_name": string,"sender_id": string | null
                  }
                  ComputedFields: never
                  Insert: {
                    "attachment_path"?: string | null,"body"?: string | null,"conversation_id": string,"created_at"?: string,"id"?: string,"read_at"?: string | null,"sender_display_name": string,"sender_id"?: string | null
                  }
                  Update: {
                    "attachment_path"?: string | null,"body"?: string | null,"conversation_id"?: string,"created_at"?: string,"id"?: string,"read_at"?: string | null,"sender_display_name"?: string,"sender_id"?: string | null
                  }
                  Relationships: [
                    {
      foreignKeyName: "messages_conversation_id_fkey"
      columns: ["conversation_id"]
isOneToOne: false
      referencedRelation: "conversations"
      referencedColumns: ["id"]
    },{
      foreignKeyName: "messages_sender_id_fkey"
      columns: ["sender_id"]
isOneToOne: false
      referencedRelation: "profiles"
      referencedColumns: ["id"]
    }
                  ]
                },"notifications": {
                  Row: {
                    "body": string,"created_at": string,"deep_link": string | null,"id": string,"payload": NonNullable<Json>,"read_at": string | null,"title": string,"type": string,"user_id": string
                  }
                  ComputedFields: never
                  Insert: {
                    "body": string,"created_at"?: string,"deep_link"?: string | null,"id"?: string,"payload"?: NonNullable<Json>,"read_at"?: string | null,"title": string,"type": string,"user_id": string
                  }
                  Update: {
                    "body"?: string,"created_at"?: string,"deep_link"?: string | null,"id"?: string,"payload"?: NonNullable<Json>,"read_at"?: string | null,"title"?: string,"type"?: string,"user_id"?: string
                  }
                  Relationships: [
                    {
      foreignKeyName: "notifications_user_id_fkey"
      columns: ["user_id"]
isOneToOne: false
      referencedRelation: "profiles"
      referencedColumns: ["id"]
    }
                  ]
                },"order_attachments": {
                  Row: {
                    "created_at": string,"file_path": string,"id": string,"order_id": string,"stage": Database["public"]['Enums']["attachment_stage"],"uploaded_by": string
                  }
                  ComputedFields: never
                  Insert: {
                    "created_at"?: string,"file_path": string,"id"?: string,"order_id": string,"stage"?: Database["public"]['Enums']["attachment_stage"],"uploaded_by": string
                  }
                  Update: {
                    "created_at"?: string,"file_path"?: string,"id"?: string,"order_id"?: string,"stage"?: Database["public"]['Enums']["attachment_stage"],"uploaded_by"?: string
                  }
                  Relationships: [
                    {
      foreignKeyName: "order_attachments_order_id_fkey"
      columns: ["order_id"]
isOneToOne: false
      referencedRelation: "orders"
      referencedColumns: ["id"]
    },{
      foreignKeyName: "order_attachments_uploaded_by_fkey"
      columns: ["uploaded_by"]
isOneToOne: false
      referencedRelation: "profiles"
      referencedColumns: ["id"]
    }
                  ]
                },"order_private_details": {
                  Row: {
                    "access_notes": string | null,"apartment_details": string | null,"contact_phone": string,"contact_telegram": string | null,"contact_viber": string | null,"created_at": string,"exact_address": string | null,"order_id": string,"updated_at": string
                  }
                  ComputedFields: never
                  Insert: {
                    "access_notes"?: string | null,"apartment_details"?: string | null,"contact_phone": string,"contact_telegram"?: string | null,"contact_viber"?: string | null,"created_at"?: string,"exact_address"?: string | null,"order_id": string,"updated_at"?: string
                  }
                  Update: {
                    "access_notes"?: string | null,"apartment_details"?: string | null,"contact_phone"?: string,"contact_telegram"?: string | null,"contact_viber"?: string | null,"created_at"?: string,"exact_address"?: string | null,"order_id"?: string,"updated_at"?: string
                  }
                  Relationships: [
                    {
      foreignKeyName: "order_private_details_order_id_fkey"
      columns: ["order_id"]
isOneToOne: true
      referencedRelation: "orders"
      referencedColumns: ["id"]
    }
                  ]
                },"order_status_history": {
                  Row: {
                    "changed_by": string | null,"created_at": string,"from_status": Database["public"]['Enums']["order_status"] | null,"id": number,"order_id": string,"reason": string | null,"to_status": Database["public"]['Enums']["order_status"]
                  }
                  ComputedFields: never
                  Insert: {
                    "changed_by"?: string | null,"created_at"?: string,"from_status"?: Database["public"]['Enums']["order_status"] | null,"id"?: number,"order_id": string,"reason"?: string | null,"to_status": Database["public"]['Enums']["order_status"]
                  }
                  Update: {
                    "changed_by"?: string | null,"created_at"?: string,"from_status"?: Database["public"]['Enums']["order_status"] | null,"id"?: number,"order_id"?: string,"reason"?: string | null,"to_status"?: Database["public"]['Enums']["order_status"]
                  }
                  Relationships: [
                    {
      foreignKeyName: "order_status_history_order_id_fkey"
      columns: ["order_id"]
isOneToOne: false
      referencedRelation: "orders"
      referencedColumns: ["id"]
    }
                  ]
                },"orders": {
                  Row: {
                    "approx_location": unknown,"assigned_specialist_id": string | null,"budget_from": number | null,"budget_to": number | null,"category_id": number,"client_id": string,"completed_at": string | null,"created_at": string,"description": string | null,"district_name": string | null,"expires_at": string | null,"id": string,"order_type": Database["public"]['Enums']["order_type"],"preferred_date": string | null,"preferred_time_slot": string | null,"pricing_type": Database["public"]['Enums']["pricing_type"],"proposals_count": number,"referral_contact_reveal_id": string | null,"reminder_sent_at": string | null,"service_mode": Database["public"]['Enums']["service_mode"],"settlement_id": number | null,"status": Database["public"]['Enums']["order_status"],"title": string,"updated_at": string
                  }
                  ComputedFields: never
                  Insert: {
                    "approx_location"?: unknown,"assigned_specialist_id"?: string | null,"budget_from"?: number | null,"budget_to"?: number | null,"category_id": number,"client_id": string,"completed_at"?: string | null,"created_at"?: string,"description"?: string | null,"district_name"?: string | null,"expires_at"?: string | null,"id"?: string,"order_type": Database["public"]['Enums']["order_type"],"preferred_date"?: string | null,"preferred_time_slot"?: string | null,"pricing_type"?: Database["public"]['Enums']["pricing_type"],"proposals_count"?: number,"referral_contact_reveal_id"?: string | null,"reminder_sent_at"?: string | null,"service_mode"?: Database["public"]['Enums']["service_mode"],"settlement_id"?: number | null,"status": Database["public"]['Enums']["order_status"],"title": string,"updated_at"?: string
                  }
                  Update: {
                    "approx_location"?: unknown,"assigned_specialist_id"?: string | null,"budget_from"?: number | null,"budget_to"?: number | null,"category_id"?: number,"client_id"?: string,"completed_at"?: string | null,"created_at"?: string,"description"?: string | null,"district_name"?: string | null,"expires_at"?: string | null,"id"?: string,"order_type"?: Database["public"]['Enums']["order_type"],"preferred_date"?: string | null,"preferred_time_slot"?: string | null,"pricing_type"?: Database["public"]['Enums']["pricing_type"],"proposals_count"?: number,"referral_contact_reveal_id"?: string | null,"reminder_sent_at"?: string | null,"service_mode"?: Database["public"]['Enums']["service_mode"],"settlement_id"?: number | null,"status"?: Database["public"]['Enums']["order_status"],"title"?: string,"updated_at"?: string
                  }
                  Relationships: [
                    {
      foreignKeyName: "orders_assigned_specialist_id_fkey"
      columns: ["assigned_specialist_id"]
isOneToOne: false
      referencedRelation: "specialist_profiles"
      referencedColumns: ["user_id"]
    },{
      foreignKeyName: "orders_category_id_fkey"
      columns: ["category_id"]
isOneToOne: false
      referencedRelation: "categories"
      referencedColumns: ["id"]
    },{
      foreignKeyName: "orders_client_id_fkey"
      columns: ["client_id"]
isOneToOne: false
      referencedRelation: "profiles"
      referencedColumns: ["id"]
    },{
      foreignKeyName: "orders_referral_contact_reveal_id_fkey"
      columns: ["referral_contact_reveal_id"]
isOneToOne: true
      referencedRelation: "contact_reveals"
      referencedColumns: ["id"]
    },{
      foreignKeyName: "orders_settlement_id_fkey"
      columns: ["settlement_id"]
isOneToOne: false
      referencedRelation: "ua_settlements"
      referencedColumns: ["id"]
    }
                  ]
                },"portfolio_items": {
                  Row: {
                    "caption": string | null,"category_id": number | null,"created_at": string,"id": string,"image_path": string,"sort_order": number,"specialist_id": string
                  }
                  ComputedFields: never
                  Insert: {
                    "caption"?: string | null,"category_id"?: number | null,"created_at"?: string,"id"?: string,"image_path": string,"sort_order"?: number,"specialist_id": string
                  }
                  Update: {
                    "caption"?: string | null,"category_id"?: number | null,"created_at"?: string,"id"?: string,"image_path"?: string,"sort_order"?: number,"specialist_id"?: string
                  }
                  Relationships: [
                    {
      foreignKeyName: "portfolio_items_category_id_fkey"
      columns: ["category_id"]
isOneToOne: false
      referencedRelation: "categories"
      referencedColumns: ["id"]
    },{
      foreignKeyName: "portfolio_items_specialist_id_fkey"
      columns: ["specialist_id"]
isOneToOne: false
      referencedRelation: "specialist_profiles"
      referencedColumns: ["user_id"]
    }
                  ]
                },"profiles": {
                  Row: {
                    "active_mode": Database["public"]['Enums']["app_mode"],"avatar_url": string | null,"ban_reason": string | null,"created_at": string,"default_settlement_id": number | null,"deleted_at": string | null,"full_name": string,"id": string,"is_banned": boolean,"is_phone_verified": boolean,"phone_hash": string | null,"phone_public": string | null,"telegram_username": string | null,"updated_at": string,"viber_phone": string | null
                  }
                  ComputedFields: never
                  Insert: {
                    "active_mode"?: Database["public"]['Enums']["app_mode"],"avatar_url"?: string | null,"ban_reason"?: string | null,"created_at"?: string,"default_settlement_id"?: number | null,"deleted_at"?: string | null,"full_name": string,"id": string,"is_banned"?: boolean,"is_phone_verified"?: boolean,"phone_hash"?: string | null,"phone_public"?: string | null,"telegram_username"?: string | null,"updated_at"?: string,"viber_phone"?: string | null
                  }
                  Update: {
                    "active_mode"?: Database["public"]['Enums']["app_mode"],"avatar_url"?: string | null,"ban_reason"?: string | null,"created_at"?: string,"default_settlement_id"?: number | null,"deleted_at"?: string | null,"full_name"?: string,"id"?: string,"is_banned"?: boolean,"is_phone_verified"?: boolean,"phone_hash"?: string | null,"phone_public"?: string | null,"telegram_username"?: string | null,"updated_at"?: string,"viber_phone"?: string | null
                  }
                  Relationships: [
                    {
      foreignKeyName: "profiles_default_settlement_id_fkey"
      columns: ["default_settlement_id"]
isOneToOne: false
      referencedRelation: "ua_settlements"
      referencedColumns: ["id"]
    }
                  ]
                },"promotions": {
                  Row: {
                    "category_id": number | null,"created_at": string,"ends_at": string,"id": string,"promo_type": string,"settlement_id": number | null,"specialist_id": string,"starts_at": string,"status": string
                  }
                  ComputedFields: never
                  Insert: {
                    "category_id"?: number | null,"created_at"?: string,"ends_at": string,"id"?: string,"promo_type": string,"settlement_id"?: number | null,"specialist_id": string,"starts_at": string,"status": string
                  }
                  Update: {
                    "category_id"?: number | null,"created_at"?: string,"ends_at"?: string,"id"?: string,"promo_type"?: string,"settlement_id"?: number | null,"specialist_id"?: string,"starts_at"?: string,"status"?: string
                  }
                  Relationships: [
                    {
      foreignKeyName: "promotions_category_id_fkey"
      columns: ["category_id"]
isOneToOne: false
      referencedRelation: "categories"
      referencedColumns: ["id"]
    },{
      foreignKeyName: "promotions_settlement_id_fkey"
      columns: ["settlement_id"]
isOneToOne: false
      referencedRelation: "ua_settlements"
      referencedColumns: ["id"]
    },{
      foreignKeyName: "promotions_specialist_id_fkey"
      columns: ["specialist_id"]
isOneToOne: false
      referencedRelation: "specialist_profiles"
      referencedColumns: ["user_id"]
    }
                  ]
                },"proposals": {
                  Row: {
                    "created_at": string,"estimated_duration": string | null,"id": string,"message": string,"order_id": string,"price_amount": number | null,"pricing_type": Database["public"]['Enums']["pricing_type"],"specialist_id": string,"status": Database["public"]['Enums']["proposal_status"],"updated_at": string
                  }
                  ComputedFields: never
                  Insert: {
                    "created_at"?: string,"estimated_duration"?: string | null,"id"?: string,"message": string,"order_id": string,"price_amount"?: number | null,"pricing_type"?: Database["public"]['Enums']["pricing_type"],"specialist_id": string,"status"?: Database["public"]['Enums']["proposal_status"],"updated_at"?: string
                  }
                  Update: {
                    "created_at"?: string,"estimated_duration"?: string | null,"id"?: string,"message"?: string,"order_id"?: string,"price_amount"?: number | null,"pricing_type"?: Database["public"]['Enums']["pricing_type"],"specialist_id"?: string,"status"?: Database["public"]['Enums']["proposal_status"],"updated_at"?: string
                  }
                  Relationships: [
                    {
      foreignKeyName: "proposals_order_id_fkey"
      columns: ["order_id"]
isOneToOne: false
      referencedRelation: "orders"
      referencedColumns: ["id"]
    },{
      foreignKeyName: "proposals_specialist_id_fkey"
      columns: ["specialist_id"]
isOneToOne: false
      referencedRelation: "specialist_profiles"
      referencedColumns: ["user_id"]
    }
                  ]
                },"push_tokens": {
                  Row: {
                    "device_id": string | null,"expo_push_token": string,"id": string,"is_active": boolean,"platform": string,"updated_at": string,"user_id": string
                  }
                  ComputedFields: never
                  Insert: {
                    "device_id"?: string | null,"expo_push_token": string,"id"?: string,"is_active"?: boolean,"platform": string,"updated_at"?: string,"user_id": string
                  }
                  Update: {
                    "device_id"?: string | null,"expo_push_token"?: string,"id"?: string,"is_active"?: boolean,"platform"?: string,"updated_at"?: string,"user_id"?: string
                  }
                  Relationships: [
                    {
      foreignKeyName: "push_tokens_user_id_fkey"
      columns: ["user_id"]
isOneToOne: false
      referencedRelation: "profiles"
      referencedColumns: ["id"]
    }
                  ]
                },"reports": {
                  Row: {
                    "created_at": string,"description": string | null,"evidence_paths": (string)[],"id": string,"reason": string,"reporter_id": string,"resolution_note": string | null,"resolved_at": string | null,"resolved_by": string | null,"status": Database["public"]['Enums']["report_status"],"target_id": string,"target_type": string
                  }
                  ComputedFields: never
                  Insert: {
                    "created_at"?: string,"description"?: string | null,"evidence_paths"?: (string)[],"id"?: string,"reason": string,"reporter_id": string,"resolution_note"?: string | null,"resolved_at"?: string | null,"resolved_by"?: string | null,"status"?: Database["public"]['Enums']["report_status"],"target_id": string,"target_type": string
                  }
                  Update: {
                    "created_at"?: string,"description"?: string | null,"evidence_paths"?: (string)[],"id"?: string,"reason"?: string,"reporter_id"?: string,"resolution_note"?: string | null,"resolved_at"?: string | null,"resolved_by"?: string | null,"status"?: Database["public"]['Enums']["report_status"],"target_id"?: string,"target_type"?: string
                  }
                  Relationships: [
                    {
      foreignKeyName: "reports_reporter_id_fkey"
      columns: ["reporter_id"]
isOneToOne: false
      referencedRelation: "profiles"
      referencedColumns: ["id"]
    }
                  ]
                },"reviews": {
                  Row: {
                    "author_display_name": string,"author_id": string | null,"author_role": Database["public"]['Enums']["app_mode"],"comment": string | null,"created_at": string,"id": string,"is_hidden": boolean,"is_verified_order": boolean,"order_id": string,"photo_paths": (string)[],"rating_overall": number,"rating_price": number | null,"rating_punctuality": number | null,"rating_quality": number | null,"rating_weight": number,"reviewer_phone_hash": string | null,"target_user_id": string
                  }
                  ComputedFields: never
                  Insert: {
                    "author_display_name": string,"author_id"?: string | null,"author_role": Database["public"]['Enums']["app_mode"],"comment"?: string | null,"created_at"?: string,"id"?: string,"is_hidden"?: boolean,"is_verified_order"?: boolean,"order_id": string,"photo_paths"?: (string)[],"rating_overall": number,"rating_price"?: number | null,"rating_punctuality"?: number | null,"rating_quality"?: number | null,"rating_weight"?: number,"reviewer_phone_hash"?: string | null,"target_user_id": string
                  }
                  Update: {
                    "author_display_name"?: string,"author_id"?: string | null,"author_role"?: Database["public"]['Enums']["app_mode"],"comment"?: string | null,"created_at"?: string,"id"?: string,"is_hidden"?: boolean,"is_verified_order"?: boolean,"order_id"?: string,"photo_paths"?: (string)[],"rating_overall"?: number,"rating_price"?: number | null,"rating_punctuality"?: number | null,"rating_quality"?: number | null,"rating_weight"?: number,"reviewer_phone_hash"?: string | null,"target_user_id"?: string
                  }
                  Relationships: [
                    {
      foreignKeyName: "reviews_author_id_fkey"
      columns: ["author_id"]
isOneToOne: false
      referencedRelation: "profiles"
      referencedColumns: ["id"]
    },{
      foreignKeyName: "reviews_order_id_fkey"
      columns: ["order_id"]
isOneToOne: false
      referencedRelation: "orders"
      referencedColumns: ["id"]
    },{
      foreignKeyName: "reviews_target_user_id_fkey"
      columns: ["target_user_id"]
isOneToOne: false
      referencedRelation: "profiles"
      referencedColumns: ["id"]
    }
                  ]
                },"specialist_categories": {
                  Row: {
                    "category_id": number,"description": string | null,"price_from": number | null,"price_to": number | null,"pricing_type": Database["public"]['Enums']["pricing_type"],"specialist_id": string
                  }
                  ComputedFields: never
                  Insert: {
                    "category_id": number,"description"?: string | null,"price_from"?: number | null,"price_to"?: number | null,"pricing_type"?: Database["public"]['Enums']["pricing_type"],"specialist_id": string
                  }
                  Update: {
                    "category_id"?: number,"description"?: string | null,"price_from"?: number | null,"price_to"?: number | null,"pricing_type"?: Database["public"]['Enums']["pricing_type"],"specialist_id"?: string
                  }
                  Relationships: [
                    {
      foreignKeyName: "specialist_categories_category_id_fkey"
      columns: ["category_id"]
isOneToOne: false
      referencedRelation: "categories"
      referencedColumns: ["id"]
    },{
      foreignKeyName: "specialist_categories_specialist_id_fkey"
      columns: ["specialist_id"]
isOneToOne: false
      referencedRelation: "specialist_profiles"
      referencedColumns: ["user_id"]
    }
                  ]
                },"specialist_profiles": {
                  Row: {
                    "base_location": unknown,"base_settlement_id": number,"bio": string | null,"completed_orders_count": number,"created_at": string,"display_name": string,"experience_years": number | null,"is_active": boolean,"is_pro": boolean,"is_verified": boolean,"pro_until": string | null,"rating_avg": number,"response_time_minutes": number | null,"reviews_count": number,"service_modes": (Database["public"]['Enums']["service_mode"])[],"service_radius_km": number,"specialist_type": Database["public"]['Enums']["specialist_type"],"tax_id_public": string | null,"tax_id_type": Database["public"]['Enums']["tax_id_type"] | null,"updated_at": string,"user_id": string,"verified_at": string | null,"verified_reviews_count": number
                  }
                  ComputedFields: never
                  Insert: {
                    "base_location": unknown,"base_settlement_id": number,"bio"?: string | null,"completed_orders_count"?: number,"created_at"?: string,"display_name": string,"experience_years"?: number | null,"is_active"?: boolean,"is_pro"?: boolean,"is_verified"?: boolean,"pro_until"?: string | null,"rating_avg"?: number,"response_time_minutes"?: number | null,"reviews_count"?: number,"service_modes"?: (Database["public"]['Enums']["service_mode"])[],"service_radius_km"?: number,"specialist_type"?: Database["public"]['Enums']["specialist_type"],"tax_id_public"?: string | null,"tax_id_type"?: Database["public"]['Enums']["tax_id_type"] | null,"updated_at"?: string,"user_id": string,"verified_at"?: string | null,"verified_reviews_count"?: number
                  }
                  Update: {
                    "base_location"?: unknown,"base_settlement_id"?: number,"bio"?: string | null,"completed_orders_count"?: number,"created_at"?: string,"display_name"?: string,"experience_years"?: number | null,"is_active"?: boolean,"is_pro"?: boolean,"is_verified"?: boolean,"pro_until"?: string | null,"rating_avg"?: number,"response_time_minutes"?: number | null,"reviews_count"?: number,"service_modes"?: (Database["public"]['Enums']["service_mode"])[],"service_radius_km"?: number,"specialist_type"?: Database["public"]['Enums']["specialist_type"],"tax_id_public"?: string | null,"tax_id_type"?: Database["public"]['Enums']["tax_id_type"] | null,"updated_at"?: string,"user_id"?: string,"verified_at"?: string | null,"verified_reviews_count"?: number
                  }
                  Relationships: [
                    {
      foreignKeyName: "specialist_profiles_base_settlement_id_fkey"
      columns: ["base_settlement_id"]
isOneToOne: false
      referencedRelation: "ua_settlements"
      referencedColumns: ["id"]
    },{
      foreignKeyName: "specialist_profiles_user_id_fkey"
      columns: ["user_id"]
isOneToOne: true
      referencedRelation: "profiles"
      referencedColumns: ["id"]
    }
                  ]
                },"specialist_service_areas": {
                  Row: {
                    "id": number,"radius_km": number,"settlement_id": number,"specialist_id": string
                  }
                  ComputedFields: never
                  Insert: {
                    "id"?: number,"radius_km"?: number,"settlement_id": number,"specialist_id": string
                  }
                  Update: {
                    "id"?: number,"radius_km"?: number,"settlement_id"?: number,"specialist_id"?: string
                  }
                  Relationships: [
                    {
      foreignKeyName: "specialist_service_areas_settlement_id_fkey"
      columns: ["settlement_id"]
isOneToOne: false
      referencedRelation: "ua_settlements"
      referencedColumns: ["id"]
    },{
      foreignKeyName: "specialist_service_areas_specialist_id_fkey"
      columns: ["specialist_id"]
isOneToOne: false
      referencedRelation: "specialist_profiles"
      referencedColumns: ["user_id"]
    }
                  ]
                },"ua_settlements": {
                  Row: {
                    "center_point": unknown,"google_place_id": string | null,"hromada_uk": string | null,"id": number,"is_pilot_city": boolean,"katottg_code": string,"name_uk": string,"oblast_uk": string,"population": number | null,"raion_uk": string | null,"settlement_type": string
                  }
                  ComputedFields: never
                  Insert: {
                    "center_point": unknown,"google_place_id"?: string | null,"hromada_uk"?: string | null,"id"?: number,"is_pilot_city"?: boolean,"katottg_code": string,"name_uk": string,"oblast_uk": string,"population"?: number | null,"raion_uk"?: string | null,"settlement_type": string
                  }
                  Update: {
                    "center_point"?: unknown,"google_place_id"?: string | null,"hromada_uk"?: string | null,"id"?: number,"is_pilot_city"?: boolean,"katottg_code"?: string,"name_uk"?: string,"oblast_uk"?: string,"population"?: number | null,"raion_uk"?: string | null,"settlement_type"?: string
                  }
                  Relationships: [
                    
                  ]
                },"verification_requests": {
                  Row: {
                    "business_name": string | null,"created_at": string,"decided_at": string | null,"decided_by": string | null,"decision_reason": string | null,"document_hash": string,"document_type": string,"files_purge_after": string | null,"files_purged_at": string | null,"id": string,"id_back_path": string | null,"id_front_path": string | null,"registry_snapshot": Json | null,"selfie_path": string | null,"specialist_type": Database["public"]['Enums']["specialist_type"],"status": Database["public"]['Enums']["verification_status"],"tax_id_private": string | null,"tax_id_type": Database["public"]['Enums']["tax_id_type"] | null,"user_id": string,"verification_method": Database["public"]['Enums']["verification_method"]
                  }
                  ComputedFields: never
                  Insert: {
                    "business_name"?: string | null,"created_at"?: string,"decided_at"?: string | null,"decided_by"?: string | null,"decision_reason"?: string | null,"document_hash": string,"document_type": string,"files_purge_after"?: string | null,"files_purged_at"?: string | null,"id"?: string,"id_back_path"?: string | null,"id_front_path"?: string | null,"registry_snapshot"?: Json | null,"selfie_path"?: string | null,"specialist_type": Database["public"]['Enums']["specialist_type"],"status"?: Database["public"]['Enums']["verification_status"],"tax_id_private"?: string | null,"tax_id_type"?: Database["public"]['Enums']["tax_id_type"] | null,"user_id": string,"verification_method"?: Database["public"]['Enums']["verification_method"]
                  }
                  Update: {
                    "business_name"?: string | null,"created_at"?: string,"decided_at"?: string | null,"decided_by"?: string | null,"decision_reason"?: string | null,"document_hash"?: string,"document_type"?: string,"files_purge_after"?: string | null,"files_purged_at"?: string | null,"id"?: string,"id_back_path"?: string | null,"id_front_path"?: string | null,"registry_snapshot"?: Json | null,"selfie_path"?: string | null,"specialist_type"?: Database["public"]['Enums']["specialist_type"],"status"?: Database["public"]['Enums']["verification_status"],"tax_id_private"?: string | null,"tax_id_type"?: Database["public"]['Enums']["tax_id_type"] | null,"user_id"?: string,"verification_method"?: Database["public"]['Enums']["verification_method"]
                  }
                  Relationships: [
                    {
      foreignKeyName: "verification_requests_user_id_fkey"
      columns: ["user_id"]
isOneToOne: false
      referencedRelation: "profiles"
      referencedColumns: ["id"]
    }
                  ]
                },"wallet_transactions": {
                  Row: {
                    "amount_kopiyky": number,"created_at": string,"id": string,"idempotency_key": string,"meta": NonNullable<Json>,"reference_id": string | null,"reference_type": string | null,"tx_type": string,"wallet_user_id": string
                  }
                  ComputedFields: never
                  Insert: {
                    "amount_kopiyky": number,"created_at"?: string,"id"?: string,"idempotency_key": string,"meta"?: NonNullable<Json>,"reference_id"?: string | null,"reference_type"?: string | null,"tx_type": string,"wallet_user_id": string
                  }
                  Update: {
                    "amount_kopiyky"?: number,"created_at"?: string,"id"?: string,"idempotency_key"?: string,"meta"?: NonNullable<Json>,"reference_id"?: string | null,"reference_type"?: string | null,"tx_type"?: string,"wallet_user_id"?: string
                  }
                  Relationships: [
                    {
      foreignKeyName: "wallet_transactions_wallet_user_id_fkey"
      columns: ["wallet_user_id"]
isOneToOne: false
      referencedRelation: "wallets"
      referencedColumns: ["user_id"]
    }
                  ]
                },"wallets": {
                  Row: {
                    "balance_kopiyky": number,"currency": string,"updated_at": string,"user_id": string
                  }
                  ComputedFields: never
                  Insert: {
                    "balance_kopiyky"?: number,"currency"?: string,"updated_at"?: string,"user_id": string
                  }
                  Update: {
                    "balance_kopiyky"?: number,"currency"?: string,"updated_at"?: string,"user_id"?: string
                  }
                  Relationships: [
                    {
      foreignKeyName: "wallets_user_id_fkey"
      columns: ["user_id"]
isOneToOne: true
      referencedRelation: "profiles"
      referencedColumns: ["id"]
    }
                  ]
                }
          }
          Views: {
            "order_media_gallery": {
                  Row: {
                    "actor_id": string | null,"created_at": string | null,"file_path": string | null,"order_id": string | null,"source_id": string | null,"source_type": string | null,"stage": string | null
                  }
                  ComputedFields: never
                  Relationships: [
                    
                  ]
                }
          }
          Functions: {
            "accept_proposal":
{ Args: { "p_proposal_id": string }; Returns: Json
                           },
"confirm_followup_order":
{ Args: { "p_category_id": number,"p_contact_reveal_id": string,"p_service_date"?: string,"p_title": string }; Returns: Json
                           },
"create_direct_order":
{ Args: { "p_access_notes"?: string,"p_apartment_details"?: string,"p_budget_from"?: number,"p_budget_to"?: number,"p_category_id": number,"p_contact_phone"?: string,"p_contact_telegram"?: string,"p_contact_viber"?: string,"p_description": string,"p_exact_address"?: string,"p_photo_paths"?: (string)[],"p_preferred_date": string,"p_preferred_time_slot": string,"p_service_mode": Database["public"]['Enums']["service_mode"],"p_settlement_id": number,"p_specialist_id": string,"p_title": string }; Returns: Json
                           },
"create_tender_order":
{ Args: { "p_access_notes"?: string,"p_apartment_details"?: string,"p_approx_lat"?: number,"p_approx_lng"?: number,"p_budget_from"?: number,"p_budget_to"?: number,"p_category_id": number,"p_contact_phone"?: string,"p_contact_telegram"?: string,"p_contact_viber"?: string,"p_description": string,"p_district_name"?: string,"p_exact_address"?: string,"p_photo_paths"?: (string)[],"p_preferred_date"?: string,"p_pricing_type"?: Database["public"]['Enums']["pricing_type"],"p_service_mode": Database["public"]['Enums']["service_mode"],"p_settlement_id": number,"p_title": string }; Returns: Json
                           },
"cron_cleanup_geocoding_cache":
{ Args: Record<PropertyKey, never>; Returns: number
                           },
"cron_cleanup_phone_cooldowns":
{ Args: Record<PropertyKey, never>; Returns: number
                           },
"cron_expire_orders":
{ Args: Record<PropertyKey, never>; Returns: number
                           },
"custom_access_token_hook":
{ Args: { "event": Json }; Returns: Json
                           },
"is_moderator":
{ Args: Record<PropertyKey, never>; Returns: boolean
                           },
"is_super_admin":
{ Args: Record<PropertyKey, never>; Returns: boolean
                           },
"log_contact_reveal":
{ Args: { "p_channel"?: Database["public"]['Enums']["contact_channel"],"p_specialist_id": string }; Returns: Json
                           },
"recalculate_specialist_rating":
{ Args: { "p_specialist_id": string }; Returns: number
                           },
"request_account_deletion":
{ Args: { "p_reason"?: string }; Returns: Json
                           },
"respond_direct_order":
{ Args: { "p_action": string,"p_new_date"?: string,"p_new_time_slot"?: string,"p_order_id": string,"p_reason"?: string }; Returns: Json
                           },
"respond_followup_order":
{ Args: { "p_decision": string,"p_order_id": string,"p_reason"?: string }; Returns: Json
                           },
"search_open_tenders":
{ Args: { "p_category_ids"?: (number)[],"p_cursor_created_at"?: string,"p_cursor_id"?: string,"p_lat"?: number,"p_limit"?: number,"p_lng"?: number,"p_radius_km"?: number,"p_service_mode"?: Database["public"]['Enums']["service_mode"],"p_settlement_id"?: number }; Returns: {
              "already_proposed": boolean,"budget_from": number,"budget_to": number,"category_id": number,"created_at": string,"description": string,"district_name": string,"order_id": string,"preview_photo": string,"pricing_type": Database["public"]['Enums']["pricing_type"],"proposals_count": number,"service_mode": Database["public"]['Enums']["service_mode"],"settlement_name": string,"title": string
            }[]
                           },
"search_specialists":
{ Args: { "p_category_id"?: number,"p_lat"?: number,"p_limit"?: number,"p_lng"?: number,"p_min_rating"?: number,"p_offset"?: number,"p_query"?: string,"p_radius_km"?: number,"p_service_mode"?: Database["public"]['Enums']["service_mode"],"p_settlement_id"?: number,"p_sort"?: string,"p_verified_only"?: boolean }; Returns: {
              "avatar_url": string,"base_settlement_name": string,"display_name": string,"distance_km": number,"is_pro": boolean,"is_verified": boolean,"price_from": number,"rating_avg": number,"reviews_count": number,"specialist_type": Database["public"]['Enums']["specialist_type"],"tax_id_public": string,"user_id": string,"verified_reviews_count": number
            }[]
                           },
"send_chat_message":
{ Args: { "p_attachment_path"?: string,"p_body"?: string,"p_conversation_id": string }; Returns: Json
                           },
"submit_proposal":
{ Args: { "p_estimated_duration": string,"p_message": string,"p_order_id": string,"p_price_amount": number,"p_pricing_type": Database["public"]['Enums']["pricing_type"] }; Returns: Json
                           },
"submit_review":
{ Args: { "p_comment"?: string,"p_order_id": string,"p_photo_paths"?: (string)[],"p_rating_overall": number,"p_rating_price"?: number,"p_rating_punctuality"?: number,"p_rating_quality"?: number }; Returns: Json
                           },
"transition_order_status":
{ Args: { "p_order_id": string,"p_reason"?: string,"p_to_status": Database["public"]['Enums']["order_status"] }; Returns: Json
                           },
"withdraw_proposal":
{ Args: { "p_proposal_id": string }; Returns: Json
                           }
          }
          Enums: {
            "admin_role": "moderator"|"super_admin","app_mode": "client"|"specialist","attachment_stage": "initial"|"progress"|"completion","contact_channel": "phone"|"telegram"|"viber","export_job_status": "queued"|"processing"|"ready"|"failed"|"expired","order_status": "draft"|"open"|"assigned"|"requested"|"accepted"|"declined"|"rescheduled"|"pending_confirmation"|"confirmed"|"rejected"|"in_progress"|"completed"|"cancelled"|"expired"|"disputed","order_type": "tender"|"direct"|"direct_followup","pricing_type": "fixed"|"hourly"|"negotiable","proposal_status": "pending"|"accepted"|"rejected"|"withdrawn"|"expired","report_status": "open"|"in_review"|"resolved"|"dismissed","service_mode": "at_client"|"at_specialist"|"online","specialist_type": "individual"|"fop"|"company","tax_id_type": "rnokpp"|"edrpou","verification_method": "api"|"manual","verification_status": "pending"|"in_review"|"approved"|"rejected"
          }
          CompositeTypes: {
            [_ in never]: never
          }
        }
}

type DatabaseWithoutInternals = Omit<Database, '__InternalSupabase'>

type DefaultSchema = DatabaseWithoutInternals[Extract<keyof Database, "public">]

export type Tables<
  DefaultSchemaTableNameOrOptions extends
    | keyof (DefaultSchema["Tables"] & DefaultSchema["Views"])
    | { schema: keyof DatabaseWithoutInternals },
  TableName extends DefaultSchemaTableNameOrOptions extends {
    schema: keyof DatabaseWithoutInternals
  }
    ? keyof (DatabaseWithoutInternals[DefaultSchemaTableNameOrOptions["schema"]]["Tables"] &
        DatabaseWithoutInternals[DefaultSchemaTableNameOrOptions["schema"]]["Views"])
    : never = never
> = DefaultSchemaTableNameOrOptions extends { schema: keyof DatabaseWithoutInternals }
  ? (DatabaseWithoutInternals[DefaultSchemaTableNameOrOptions["schema"]]["Tables"] &
      DatabaseWithoutInternals[DefaultSchemaTableNameOrOptions["schema"]]["Views"])[TableName] extends {
      Row: infer R
    }
    ? R
    : never
  : DefaultSchemaTableNameOrOptions extends keyof (DefaultSchema["Tables"] & DefaultSchema["Views"])
  ? (DefaultSchema["Tables"] & DefaultSchema["Views"])[DefaultSchemaTableNameOrOptions] extends {
      Row: infer R
    }
    ? R
    : never
  : never

export type TablesInsert<
  DefaultSchemaTableNameOrOptions extends
    | keyof DefaultSchema["Tables"]
    | { schema: keyof DatabaseWithoutInternals },
  TableName extends DefaultSchemaTableNameOrOptions extends {
    schema: keyof DatabaseWithoutInternals
  }
    ? keyof DatabaseWithoutInternals[DefaultSchemaTableNameOrOptions["schema"]]["Tables"]
    : never = never
> = DefaultSchemaTableNameOrOptions extends { schema: keyof DatabaseWithoutInternals }
  ? DatabaseWithoutInternals[DefaultSchemaTableNameOrOptions["schema"]]["Tables"][TableName] extends {
      Insert: infer I
    }
    ? I
    : never
  : DefaultSchemaTableNameOrOptions extends keyof DefaultSchema["Tables"]
  ? DefaultSchema["Tables"][DefaultSchemaTableNameOrOptions] extends {
      Insert: infer I
    }
    ? I
    : never
  : never

export type TablesUpdate<
  DefaultSchemaTableNameOrOptions extends
    | keyof DefaultSchema["Tables"]
    | { schema: keyof DatabaseWithoutInternals },
  TableName extends DefaultSchemaTableNameOrOptions extends {
    schema: keyof DatabaseWithoutInternals
  }
    ? keyof DatabaseWithoutInternals[DefaultSchemaTableNameOrOptions["schema"]]["Tables"]
    : never = never
> = DefaultSchemaTableNameOrOptions extends { schema: keyof DatabaseWithoutInternals }
  ? DatabaseWithoutInternals[DefaultSchemaTableNameOrOptions["schema"]]["Tables"][TableName] extends {
      Update: infer U
    }
    ? U
    : never
  : DefaultSchemaTableNameOrOptions extends keyof DefaultSchema["Tables"]
  ? DefaultSchema["Tables"][DefaultSchemaTableNameOrOptions] extends {
      Update: infer U
    }
    ? U
    : never
  : never

export type Enums<
  DefaultSchemaEnumNameOrOptions extends
    | keyof DefaultSchema["Enums"]
    | { schema: keyof DatabaseWithoutInternals },
  EnumName extends DefaultSchemaEnumNameOrOptions extends {
    schema: keyof DatabaseWithoutInternals
  }
    ? keyof DatabaseWithoutInternals[DefaultSchemaEnumNameOrOptions["schema"]]["Enums"]
    : never = never
> = DefaultSchemaEnumNameOrOptions extends { schema: keyof DatabaseWithoutInternals }
  ? DatabaseWithoutInternals[DefaultSchemaEnumNameOrOptions["schema"]]["Enums"][EnumName]
  : DefaultSchemaEnumNameOrOptions extends keyof DefaultSchema["Enums"]
  ? DefaultSchema["Enums"][DefaultSchemaEnumNameOrOptions]
  : never

export type CompositeTypes<
  PublicCompositeTypeNameOrOptions extends
    | keyof DefaultSchema["CompositeTypes"]
    | { schema: keyof DatabaseWithoutInternals },
  CompositeTypeName extends PublicCompositeTypeNameOrOptions extends {
    schema: keyof DatabaseWithoutInternals
  }
    ? keyof DatabaseWithoutInternals[PublicCompositeTypeNameOrOptions["schema"]]["CompositeTypes"]
    : never = never
> = PublicCompositeTypeNameOrOptions extends { schema: keyof DatabaseWithoutInternals }
  ? DatabaseWithoutInternals[PublicCompositeTypeNameOrOptions["schema"]]["CompositeTypes"][CompositeTypeName]
  : PublicCompositeTypeNameOrOptions extends keyof DefaultSchema["CompositeTypes"]
  ? DefaultSchema["CompositeTypes"][PublicCompositeTypeNameOrOptions]
  : never

export const Constants = {
  "graphql_public": {
          Enums: {
            
          }
        },"public": {
          Enums: {
            "admin_role": ["moderator", "super_admin"],"app_mode": ["client", "specialist"],"attachment_stage": ["initial", "progress", "completion"],"contact_channel": ["phone", "telegram", "viber"],"export_job_status": ["queued", "processing", "ready", "failed", "expired"],"order_status": ["draft", "open", "assigned", "requested", "accepted", "declined", "rescheduled", "pending_confirmation", "confirmed", "rejected", "in_progress", "completed", "cancelled", "expired", "disputed"],"order_type": ["tender", "direct", "direct_followup"],"pricing_type": ["fixed", "hourly", "negotiable"],"proposal_status": ["pending", "accepted", "rejected", "withdrawn", "expired"],"report_status": ["open", "in_review", "resolved", "dismissed"],"service_mode": ["at_client", "at_specialist", "online"],"specialist_type": ["individual", "fop", "company"],"tax_id_type": ["rnokpp", "edrpou"],"verification_method": ["api", "manual"],"verification_status": ["pending", "in_review", "approved", "rejected"]
          }
        }
} as const
