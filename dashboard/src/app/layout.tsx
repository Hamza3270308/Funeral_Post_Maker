import type { Metadata } from "next";
import { Inter } from "next/font/google";
import "./globals.css";
import AdminAuthGate from "../components/AdminAuthGate";

const inter = Inter({ subsets: ["latin"] });

export const metadata: Metadata = {
  title: "Post Maker — Mobile Template Studio",
  description: "Admin studio to create and manage mobile editable templates",
};

export default function RootLayout({
  children,
}: Readonly<{
  children: React.ReactNode;
}>) {
  return (
    <html lang="en">
      <body className={inter.className} suppressHydrationWarning>
        <AdminAuthGate>{children}</AdminAuthGate>
      </body>
    </html>
  );
}
