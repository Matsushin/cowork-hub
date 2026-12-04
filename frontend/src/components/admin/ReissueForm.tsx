"use client";

import { reissueInvoice } from "@/app/actions/admin";
import { Field, FormErrors, FormStatus, useActionForm } from "@/components/form";
import { Button } from "@/components/ui/button";
import { Input } from "@/components/ui/input";
import { invoiceReissueSchema } from "@/lib/schemas";

/** 請求書の訂正。今の値で新しい版を出し、会員に訂正のお知らせ（理由つき）が届く */
export function ReissueForm({ invoiceId, month }: { invoiceId: number; month: string }) {
  const { state, pending, onSubmit, errors } = useActionForm(reissueInvoice.bind(null, invoiceId, month), {
    schema: invoiceReissueSchema,
    resetOnSuccess: true,
  });

  return (
    <FormErrors value={errors}>
      <form onSubmit={onSubmit} className="flex flex-wrap items-end gap-2" noValidate>
        <FormStatus state={state} />
        <Field label="訂正の理由（会員へのお知らせに載ります）" errorKey="reason">
          <Input name="reason" placeholder="例：利用の記録の漏れ" className="w-64" />
        </Field>
        <Button type="submit" size="sm" disabled={pending}>
          {pending ? "訂正しています…" : "今の値で訂正する"}
        </Button>
      </form>
    </FormErrors>
  );
}
